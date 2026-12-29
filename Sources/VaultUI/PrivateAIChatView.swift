import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct GGUFFilePicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data, .item], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: GGUFFilePicker
        init(_ parent: GGUFFilePicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { parent.onPick(url) } else { parent.onCancel() }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}

struct PrivateAIChatView: View {
    @ObservedObject private var ai = LocalAIManager.shared
    @ObservedObject private var theme = LiquidThemeManager.shared

    @State private var inputText: String = ""
    @State private var showModelManager: Bool = false
    @State private var showPromptSheet: Bool = false
    @State private var customURLText: String = ""
    @State private var showGGUFPicker: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Top Status Bar
            HStack(spacing: 10) {
                Button {
                    showModelManager = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: ai.activeModelFilename != nil ? "cpu.fill" : "arrow.down.circle.fill")
                            .foregroundColor(ai.activeModelFilename != nil ? .green : theme.accent.primary)
                        Text(ai.activeModelFilename ?? "Select / Download AI Model")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    showPromptSheet = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline)
                        .padding(8)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                if !ai.messages.isEmpty {
                    Button {
                        ai.clearChat()
                    } label: {
                        Image(systemName: "trash")
                            .font(.subheadline)
                            .foregroundColor(.red)
                            .padding(8)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            if let status = ai.statusText {
                Text(status)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                    .padding(.bottom, 4)
            }

            if ai.activeModelFilename == nil {
                deviceSetupCard
            } else {
                chatMessagesArea
                chatInputBar
            }
        }
        .sheet(isPresented: $showModelManager) {
            modelManagerSheet
        }
        .sheet(isPresented: $showPromptSheet) {
            NavigationStack {
                Form {
                    Section("System Prompt") {
                        TextEditor(text: $ai.systemPrompt)
                            .frame(minHeight: 120)
                    }
                    Section("Sampling") {
                        VStack(alignment: .leading) {
                            Text("Temperature: \(String(format: "%.2f", ai.temperature))")
                                .font(.subheadline)
                            Slider(value: $ai.temperature, in: 0.1...1.2, step: 0.05)
                        }
                    }
                }
                .navigationTitle("AI Settings")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { showPromptSheet = false }
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showGGUFPicker) {
            GGUFFilePicker(
                onPick: { url in
                    showGGUFPicker = false
                    ai.importLocalGGUF(from: url)
                },
                onCancel: {
                    showGGUFPicker = false
                }
            )
        }
    }

    // MARK: - Device Spec Auto-Selector Card (Shown when no model loaded)

    private var deviceSetupCard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                let p = ai.deviceProfile
                let rec = ai.recommendedModel

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "iphone.gen3")
                            .font(.title2)
                            .foregroundStyle(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Device Hardware Detected")
                                .font(.headline)
                            Text("\(p.friendlyModel) • \(String(format: "%.1f", p.totalRAMGB)) GB RAM • \(p.cpuCores) Cores")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Divider()

                    LabeledContent("Recommended Tier", value: p.tier.rawValue)
                        .font(.caption)
                    LabeledContent("Free Storage", value: String(format: "%.1f GB", p.freeStorageGB))
                        .font(.caption)

                    Text(p.tier.recommendationSummary)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.top, 2)
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 20)

                // Auto-Recommended Model Quick Action
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Best Match for Your iPhone")
                            .font(.caption.weight(.bold))
                            .foregroundColor(theme.accent.primary)
                        Spacer()
                        Text(String(format: "%.2f GB", rec.sizeGB))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                    }

                    Text(rec.name)
                        .font(.headline)
                    Text(rec.summary)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if ai.downloadingModelId == rec.id {
                        ProgressView(value: ai.downloadProgress)
                            .tint(theme.accent.primary)
                        HStack {
                            Text("\(Int(ai.downloadProgress * 100))% downloaded")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            Spacer()
                            Button("Cancel", role: .destructive) { ai.cancelDownload() }
                                .font(.caption)
                        }
                    } else if ai.downloadedFilenames.contains(rec.filename) {
                        Button {
                            Task { await ai.loadModel(filename: rec.filename) }
                        } label: {
                            HStack {
                                if ai.isLoadingModel { ProgressView().tint(.white) }
                                Text(ai.isLoadingModel ? "Loading Metal Engine…" : "Load Recommended Model")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .leading, endPoint: .trailing))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                        }
                        .disabled(ai.isLoadingModel)
                    } else {
                        Button {
                            ai.startDownload(model: rec)
                        } label: {
                            Label("Download Recommended Model", systemImage: "arrow.down.circle.fill")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .leading, endPoint: .trailing))
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                        }
                    }

                    Button {
                        showModelManager = true
                    } label: {
                        Text("Browse All Models / Custom GGUF URL")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 20)
            }
            .padding()
        }
    }

    // MARK: - Chat Area

    private var chatMessagesArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    if ai.messages.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.largeTitle)
                                .foregroundStyle(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                            Text("100% Offline Private AI")
                                .font(.headline)
                            Text("Running locally on Apple Metal GPU. No internet required; unloads automatically when vault locks.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 28)
                        }
                        .padding(.top, 44)
                    } else {
                        ForEach(ai.messages) { msg in
                            HStack {
                                if msg.isUser { Spacer(minLength: 44) }
                                Text(msg.text.isEmpty ? "…" : msg.text)
                                    .font(.subheadline)
                                    .foregroundColor(msg.isUser ? .white : .primary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background {
                                        if msg.isUser {
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .fill(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                                        } else {
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .fill(.ultraThinMaterial)
                                        }
                                    }
                                    .textSelection(.enabled)
                                if !msg.isUser { Spacer(minLength: 44) }
                            }
                            .id(msg.id)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .onChange(of: ai.messages.last?.text) { _ in
                if let lastId = ai.messages.last?.id {
                    proxy.scrollTo(lastId, anchor: .bottom)
                }
            }
        }
    }

    private var chatInputBar: some View {
        HStack(spacing: 8) {
            TextField("Ask anything offline…", text: $inputText, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8))

            if ai.isGenerating {
                Button {
                    ai.stopGeneration()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.title)
                        .foregroundColor(.red)
                }
            } else {
                Button {
                    let prompt = inputText
                    inputText = ""
                    ai.sendMessage(prompt)
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title)
                        .foregroundStyle(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Model Manager Sheet (Curated + Custom URL + Local GGUF Import)

    private var modelManagerSheet: some View {
        NavigationStack {
            List {
                Section("Curated Open-Weight GGUF Models") {
                    ForEach(LocalAIModelCatalog.curated) { model in
                        let isDownloaded = ai.downloadedFilenames.contains(model.filename)
                        let isLoaded = ai.activeModelFilename == model.filename
                        let isRec = ai.recommendedModel.id == model.id

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(model.name)
                                    .font(.subheadline.weight(.semibold))
                                if isRec {
                                    Text("BEST FIT")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(theme.accent.primary.opacity(0.18))
                                        .foregroundColor(theme.accent.primary)
                                        .clipShape(Capsule())
                                }
                            }
                            Text("\(String(format: "%.2f GB", model.sizeGB)) • \(model.summary)")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            if ai.downloadingModelId == model.id {
                                ProgressView(value: ai.downloadProgress)
                                HStack {
                                    Text("\(Int(ai.downloadProgress * 100))%")
                                        .font(.caption2)
                                    Spacer()
                                    Button("Cancel", role: .destructive) { ai.cancelDownload() }
                                        .font(.caption)
                                }
                            } else if isLoaded {
                                HStack {
                                    Label("Loaded in RAM", systemImage: "checkmark.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.green)
                                    Spacer()
                                    Button("Unload") { ai.unloadModel() }
                                        .font(.caption)
                                }
                            } else if isDownloaded {
                                HStack {
                                    Button("Load Model") {
                                        Task {
                                            await ai.loadModel(filename: model.filename)
                                            showModelManager = false
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .font(.caption)
                                    Spacer()
                                    Button("Delete", role: .destructive) {
                                        ai.deleteModel(filename: model.filename)
                                    }
                                    .font(.caption)
                                }
                            } else {
                                Button("Download") {
                                    ai.startDownload(model: model)
                                }
                                .buttonStyle(.bordered)
                                .font(.caption)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Custom GGUF files already downloaded/imported
                let curatedNames = Set(LocalAIModelCatalog.curated.map { $0.filename })
                let customFiles = ai.downloadedFilenames.filter { !curatedNames.contains($0) }.sorted()
                if !customFiles.isEmpty {
                    Section("My Custom GGUF Models") {
                        ForEach(customFiles, id: \.self) { file in
                            HStack {
                                Text(file)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Spacer()
                                if ai.activeModelFilename == file {
                                    Text("Active").font(.caption2).foregroundColor(.green)
                                } else {
                                    Button("Load") {
                                        Task {
                                            await ai.loadModel(filename: file)
                                            showModelManager = false
                                        }
                                    }
                                    .font(.caption)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    ai.deleteModel(filename: file)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                Section {
                    TextField("Direct .gguf URL (Hugging Face)", text: $customURLText)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    Button("Download Custom GGUF URL") {
                        ai.startCustomURLDownload(customURLText)
                        customURLText = ""
                    }
                    .disabled(customURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button {
                        showModelManager = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            showGGUFPicker = true
                        }
                    } label: {
                        Label("Import .gguf File from iPhone Files", systemImage: "folder.badge.plus")
                    }
                } header: {
                    Text("Custom GGUF Model")
                } footer: {
                    Text("Paste any direct Hugging Face .gguf download URL or import a local .gguf file. Keep models under ~2.2 GB on sideloaded builds to avoid iOS Jetsam memory termination.")
                }
            }
            .navigationTitle("Offline AI Models")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showModelManager = false }
                }
            }
        }
    }
}
