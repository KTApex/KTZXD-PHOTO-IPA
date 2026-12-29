import Foundation
import SwiftUI
import llama

struct LocalAIModelSpec: Identifiable, Codable, Equatable, Hashable {
    let id: String
    let name: String
    let filename: String
    let downloadURL: String
    let sizeGB: Double
    let minRAMGB: Double
    let summary: String
    var isCustom: Bool = false
}

struct AIChatMessage: Identifiable, Codable, Equatable {
    let id: UUID
    let isUser: Bool
    var text: String
    let timestamp: Date
}

enum LocalAIModelCatalog {
    static let curated: [LocalAIModelSpec] = [
        LocalAIModelSpec(
            id: "qwen25-1.5b-q4",
            name: "Qwen 2.5 1.5B Instruct (Q4_K_M)",
            filename: "qwen2.5-1.5b-instruct-q4_k_m.gguf",
            downloadURL: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf",
            sizeGB: 1.05,
            minRAMGB: 3.5,
            summary: "Ultra-fast multilingual model; ideal for 4 GB RAM iPhones."
        ),
        LocalAIModelSpec(
            id: "llama32-1b-q4",
            name: "Llama 3.2 1B Instruct (Q4_K_M)",
            filename: "Llama-3.2-1B-Instruct-Q4_K_M.gguf",
            downloadURL: "https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf",
            sizeGB: 0.81,
            minRAMGB: 3.5,
            summary: "Smallest footprint & fastest token speed on any iPhone."
        ),
        LocalAIModelSpec(
            id: "llama32-3b-q4",
            name: "Llama 3.2 3B Instruct (Q4_K_M)",
            filename: "Llama-3.2-3B-Instruct-Q4_K_M.gguf",
            downloadURL: "https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf",
            sizeGB: 2.02,
            minRAMGB: 5.2,
            summary: "Best all-round balance of quality & speed on 6–8 GB iPhones."
        ),
        LocalAIModelSpec(
            id: "qwen25-3b-q4",
            name: "Qwen 2.5 3B Instruct (Q4_K_M)",
            filename: "qwen2.5-3b-instruct-q4_k_m.gguf",
            downloadURL: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf",
            sizeGB: 2.10,
            minRAMGB: 5.2,
            summary: "Strong reasoning & coding on 6–8 GB iPhones."
        )
    ]

    static func recommendedModel(for profile: DeviceHardwareProfile) -> LocalAIModelSpec {
        switch profile.tier {
        case .compact:
            return curated[0] // Qwen 2.5 1.5B
        case .balanced, .pro:
            return curated[2] // Llama 3.2 3B (safe within sideloaded RAM cap)
        }
    }
}

/// Pure-Swift llama.cpp Metal inference wrapper (runs off the main thread).
final class LlamaInferenceContext: @unchecked Sendable {
    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var vocab: OpaquePointer?
    private var shouldStop: Bool = false

    init(modelPath: String, contextSize: Int = 2048, gpuLayers: Int32 = 99) throws {
        llama_backend_init()

        var mparams = llama_model_default_params()
        mparams.n_gpu_layers = gpuLayers

        guard let loadedModel = llama_model_load_from_file(modelPath, mparams) else {
            throw NSError(domain: "LocalAI", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to load GGUF model file."])
        }
        self.model = loadedModel

        var cparams = llama_context_default_params()
        let threads = max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 1))
        cparams.n_ctx = UInt32(contextSize)
        cparams.n_batch = 256
        cparams.n_threads = Int32(threads)
        cparams.n_threads_batch = Int32(threads)

        guard let createdCtx = llama_init_from_model(loadedModel, cparams) else {
            llama_model_free(loadedModel)
            self.model = nil
            throw NSError(domain: "LocalAI", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate Metal inference context (insufficient RAM)."])
        }
        self.ctx = createdCtx
        self.vocab = llama_model_get_vocab(loadedModel)
    }

    deinit {
        if let ctx = ctx { llama_free(ctx) }
        if let model = model { llama_model_free(model) }
    }

    func requestStop() {
        shouldStop = true
    }

    func generate(
        prompt: String,
        maxTokens: Int = 512,
        temperature: Float = 0.7,
        onToken: @escaping @Sendable (String) -> Void
    ) {
        guard let ctx = ctx, let vocab = vocab else { return }
        shouldStop = false

        // Clear KV cache for clean turn prompt
        if let mem = llama_get_memory(ctx) {
            llama_memory_clear(mem, true)
        }

        // Tokenize prompt
        let utf8Count = prompt.utf8.count
        let maxPromptTokens = utf8Count + 32
        var tokens = [llama_token](repeating: 0, count: maxPromptTokens)
        let nPrompt = prompt.withCString { cstr in
            llama_tokenize(vocab, cstr, Int32(utf8Count), &tokens, Int32(maxPromptTokens), true, true)
        }
        guard nPrompt > 0 else { return }
        var promptTokens = Array(tokens.prefix(Int(nPrompt)))

        // Evaluate prompt in chunks of 256
        let chunkSize = 256
        var idx = 0
        while idx < promptTokens.count {
            if shouldStop { return }
            let end = min(idx + chunkSize, promptTokens.count)
            var slice = Array(promptTokens[idx..<end])
            let decodeStatus = slice.withUnsafeMutableBufferPointer { buf -> Int32 in
                let batch = llama_batch_get_one(buf.baseAddress, Int32(buf.count))
                return llama_decode(ctx, batch)
            }
            if decodeStatus != 0 { return }
            idx = end
        }

        // Sampler chain
        let sparams = llama_sampler_chain_default_params()
        guard let sampler = llama_sampler_chain_init(sparams) else { return }
        defer { llama_sampler_free(sampler) }
        llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.9, 1))
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(temperature))
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 1...UInt32.max)))

        var utf8Buffer = Data()
        var pieceBuf = [CChar](repeating: 0, count: 128)

        for _ in 0..<maxTokens {
            if shouldStop { break }

            var nextToken = llama_sampler_sample(sampler, ctx, -1)
            if llama_vocab_is_eog(vocab, nextToken) {
                break
            }

            let nChars = llama_token_to_piece(vocab, nextToken, &pieceBuf, Int32(pieceBuf.count), 0, false)
            if nChars > 0 {
                let bytes = pieceBuf.prefix(Int(nChars)).map { UInt8(bitPattern: $0) }
                utf8Buffer.append(contentsOf: bytes)
                if let piece = String(data: utf8Buffer, encoding: .utf8) {
                    utf8Buffer.removeAll(keepingCapacity: true)
                    if piece.contains("<|im_end|>") || piece.contains("<|eot_id|>") {
                        break
                    }
                    onToken(piece)
                }
            }

            let batch = llama_batch_get_one(&nextToken, 1)
            if llama_decode(ctx, batch) != 0 {
                break
            }
        }
    }
}

@MainActor
final class LocalAIManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = LocalAIManager()

    @Published var deviceProfile: DeviceHardwareProfile = DeviceHardwareProfile.current()
    @Published var downloadedFilenames: Set<String> = []
    @Published var activeModelFilename: String? = nil
    @Published var isLoadingModel: Bool = false
    @Published var isGenerating: Bool = false
    @Published var downloadProgress: Double = 0
    @Published var downloadingModelId: String? = nil
    @Published var statusText: String? = nil
    @Published var systemPrompt: String = "You are a helpful, concise private offline assistant running locally on this iPhone."
    @Published var temperature: Double = 0.7
    @Published var messages: [AIChatMessage] = []

    private var engine: LlamaInferenceContext?
    private var downloadSession: URLSession?
    private var currentDownloadTask: URLSessionDownloadTask?
    private var targetDownloadFilename: String?
    private let fm = FileManager.default

    private var modelsDir: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("PocketBooksAIModels", isDirectory: true)
    }

    override private init() {
        super.init()
        ensureModelsDirectory()
        refreshDownloadedModels()
    }

    private func ensureModelsDirectory() {
        if !fm.fileExists(atPath: modelsDir.path) {
            try? fm.createDirectory(at: modelsDir, withIntermediateDirectories: true)
        }
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        var dir = modelsDir
        try? dir.setResourceValues(rv)
    }

    func refreshDownloadedModels() {
        deviceProfile = DeviceHardwareProfile.current()
        let files = (try? fm.contentsOfDirectory(atPath: modelsDir.path)) ?? []
        downloadedFilenames = Set(files.filter { $0.lowercased().hasSuffix(".gguf") })
    }

    var recommendedModel: LocalAIModelSpec {
        LocalAIModelCatalog.recommendedModel(for: deviceProfile)
    }

    func startDownload(model: LocalAIModelSpec) {
        guard let url = URL(string: model.downloadURL) else {
            statusText = "Invalid model download URL."
            return
        }
        cancelDownload()
        downloadingModelId = model.id
        targetDownloadFilename = model.filename
        downloadProgress = 0
        statusText = "Downloading \(model.name)…"

        let config = URLSessionConfiguration.default
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.downloadSession = session
        let task = session.downloadTask(with: url)
        self.currentDownloadTask = task
        task.resume()
    }

    func startCustomURLDownload(_ urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme, (scheme == "https" || scheme == "http") else {
            statusText = "Enter a valid direct .gguf URL."
            return
        }
        var name = url.lastPathComponent
        if !name.lowercased().hasSuffix(".gguf") {
            name = "custom_\(Int(Date().timeIntervalSince1970)).gguf"
        }
        let spec = LocalAIModelSpec(
            id: "custom_\(name)",
            name: name,
            filename: name,
            downloadURL: trimmed,
            sizeGB: 0,
            minRAMGB: 0,
            summary: "Custom GGUF model",
            isCustom: true
        )
        startDownload(model: spec)
    }

    func importLocalGGUF(from pickedURL: URL) {
        let accessed = pickedURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { pickedURL.stopAccessingSecurityScopedResource() }
            try? fm.removeItem(at: pickedURL)
        }
        var name = pickedURL.lastPathComponent
        if !name.lowercased().hasSuffix(".gguf") {
            name += ".gguf"
        }
        let dest = modelsDir.appendingPathComponent(name)
        try? fm.removeItem(at: dest)
        do {
            try fm.copyItem(at: pickedURL, to: dest)
            refreshDownloadedModels()
            statusText = "Imported \(name). Tap Load to run."
        } catch {
            statusText = "Import failed: \(error.localizedDescription)"
        }
    }

    func cancelDownload() {
        currentDownloadTask?.cancel()
        currentDownloadTask = nil
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
        downloadingModelId = nil
        targetDownloadFilename = nil
        downloadProgress = 0
    }

    func deleteModel(filename: String) {
        if activeModelFilename == filename {
            unloadModel()
        }
        try? fm.removeItem(at: modelsDir.appendingPathComponent(filename))
        refreshDownloadedModels()
        statusText = "Deleted \(filename)."
    }

    func loadModel(filename: String) async {
        unloadModel()
        let path = modelsDir.appendingPathComponent(filename).path
        guard fm.fileExists(atPath: path) else {
            statusText = "Model file missing."
            return
        }
        isLoadingModel = true
        statusText = "Loading \(filename) onto Apple Metal…"
        do {
            let loaded = try await Task.detached(priority: .userInitiated) {
                try LlamaInferenceContext(modelPath: path, contextSize: 2048, gpuLayers: 99)
            }.value
            self.engine = loaded
            self.activeModelFilename = filename
            self.statusText = "Ready (100% Offline Metal)"
        } catch {
            self.statusText = "Load failed: \(error.localizedDescription)"
        }
        isLoadingModel = false
    }

    func unloadModel() {
        engine?.requestStop()
        engine = nil
        activeModelFilename = nil
        isGenerating = false
    }

    func stopGeneration() {
        engine?.requestStop()
        isGenerating = false
    }

    func clearChat() {
        stopGeneration()
        messages.removeAll()
    }

    func sendMessage(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let activeEngine = engine, !isGenerating else { return }

        messages.append(AIChatMessage(id: UUID(), isUser: true, text: trimmed, timestamp: Date()))
        let assistantId = UUID()
        messages.append(AIChatMessage(id: assistantId, isUser: false, text: "", timestamp: Date()))
        isGenerating = true

        // Build ChatML prompt from recent conversation
        var prompt = "<|im_start|>system\n\(systemPrompt)<|im_end|>\n"
        for msg in messages.dropLast().suffix(8) {
            let role = msg.isUser ? "user" : "assistant"
            prompt += "<|im_start|>\(role)\n\(msg.text)<|im_end|>\n"
        }
        prompt += "<|im_start|>assistant\n"

        let temp = Float(temperature)
        let capturedPrompt = prompt

        Task.detached(priority: .userInitiated) { [weak self] in
            activeEngine.generate(prompt: capturedPrompt, maxTokens: 512, temperature: temp) { token in
                Task { @MainActor in
                    guard let self = self,
                          let idx = self.messages.firstIndex(where: { $0.id == assistantId }) else { return }
                    self.messages[idx].text.append(token)
                }
            }
            await MainActor.run {
                self?.isGenerating = false
            }
        }
    }

    // MARK: - URLSessionDownloadDelegate

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            self.downloadProgress = progress
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let fm = FileManager.default
        let tempCopy = fm.temporaryDirectory.appendingPathComponent("pb_gguf_\(UUID().uuidString).gguf")
        try? fm.removeItem(at: tempCopy)
        let copied = (try? fm.copyItem(at: location, to: tempCopy)) != nil

        Task { @MainActor in
            guard copied, let filename = self.targetDownloadFilename else {
                self.statusText = "Download failed to save."
                self.cancelDownload()
                return
            }
            let dest = self.modelsDir.appendingPathComponent(filename)
            try? self.fm.removeItem(at: dest)
            do {
                try self.fm.moveItem(at: tempCopy, to: dest)
                self.cancelDownload()
                self.refreshDownloadedModels()
                self.statusText = "Downloaded \(filename). Loading…"
                await self.loadModel(filename: filename)
            } catch {
                try? self.fm.removeItem(at: tempCopy)
                self.statusText = "Save error: \(error.localizedDescription)"
                self.cancelDownload()
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error else { return }
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        Task { @MainActor in
            self.statusText = "Download error: \(error.localizedDescription)"
            self.cancelDownload()
        }
    }
}
