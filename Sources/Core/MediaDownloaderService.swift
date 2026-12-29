import Foundation

enum MediaDownloadError: Error, LocalizedError {
    case invalidURL
    case noPlayableMediaFound
    case serverError(String)
    case vaultLocked

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL. Paste a valid http:// or https:// link."
        case .noPlayableMediaFound:
            return "No direct MP4/image found on this page. Tip: open the link in Vault+ -> Browser, play the video, and tap 'Grab Media', or set a Cobalt/yt-dlp API URL."
        case .serverError(let msg):
            return msg
        case .vaultLocked:
            return "Vault is locked."
        }
    }
}

struct ResolvedMediaCandidate: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let directURL: URL
    let isVideo: Bool
    let qualityLabel: String
}

@MainActor
final class MediaDownloaderService: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = MediaDownloaderService()

    @Published var isResolving: Bool = false
    @Published var isDownloading: Bool = false
    @Published var progress: Double = 0
    @Published var statusText: String? = nil
    @Published var isError: Bool = false
    @Published var candidates: [ResolvedMediaCandidate] = []
    @Published var customCobaltEndpoint: String {
        didSet {
            UserDefaults.standard.set(customCobaltEndpoint, forKey: "pb_cobalt_api_url")
        }
    }

    private var session: URLSession?
    private var activeTask: URLSessionDownloadTask?
    private var activeCandidate: ResolvedMediaCandidate?
    private weak var targetVault: VaultStore?

    private static let mobileUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    override private init() {
        self.customCobaltEndpoint = UserDefaults.standard.string(forKey: "pb_cobalt_api_url") ?? ""
        super.init()
    }

    func resolve(urlString: String) async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https") else {
            statusText = MediaDownloadError.invalidURL.localizedDescription
            isError = true
            return
        }

        isResolving = true
        isError = false
        candidates = []
        statusText = "Analyzing link…"

        do {
            let found = try await extractCandidates(from: url)
            candidates = found
            if found.isEmpty {
                statusText = MediaDownloadError.noPlayableMediaFound.localizedDescription
                isError = true
            } else {
                statusText = "Found \(found.count) downloadable stream(s). Tap to encrypt & save."
                isError = false
            }
        } catch {
            statusText = error.localizedDescription
            isError = true
        }
        isResolving = false
    }

    func downloadAndEncrypt(_ candidate: ResolvedMediaCandidate, into vault: VaultStore) {
        guard vault.isUnlocked else {
            statusText = MediaDownloadError.vaultLocked.localizedDescription
            isError = true
            return
        }
        cancelDownload()
        targetVault = vault
        activeCandidate = candidate
        isDownloading = true
        isError = false
        progress = 0
        statusText = "Downloading \(candidate.qualityLabel)…"

        var req = URLRequest(url: candidate.directURL)
        req.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")

        let cfg = URLSessionConfiguration.ephemeral // Zero disk cache/cookies
        let s = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
        self.session = s
        let task = s.downloadTask(with: req)
        self.activeTask = task
        task.resume()
    }

    func cancelDownload() {
        activeTask?.cancel()
        activeTask = nil
        session?.invalidateAndCancel()
        session = nil
        activeCandidate = nil
        isDownloading = false
        progress = 0
    }

    // MARK: - Multi-Strategy Resolver

    private func extractCandidates(from url: URL) async throws -> [ResolvedMediaCandidate] {
        let lower = url.absoluteString.lowercased()
        let host = url.host?.lowercased() ?? ""

        // 1. Direct media file URL
        if lower.hasSuffix(".mp4") || lower.hasSuffix(".mov") || lower.hasSuffix(".m4v") {
            return [ResolvedMediaCandidate(title: url.lastPathComponent, directURL: url, isVideo: true, qualityLabel: "Direct Video")]
        }
        if lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".png") || lower.hasSuffix(".webp") {
            return [ResolvedMediaCandidate(title: url.lastPathComponent, directURL: url, isVideo: false, qualityLabel: "Direct Image")]
        }

        // 2. Optional Custom Cobalt / Extractor API (great for YT / IG / TikTok / X)
        let customAPI = customCobaltEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !customAPI.isEmpty, let apiFound = try? await resolveViaCobaltAPI(apiBase: customAPI, targetURL: url.absoluteString), !apiFound.isEmpty {
            return apiFound
        }

        // 3. TikTok No-Watermark Resolver (tikwm public JSON API)
        if host.contains("tiktok.com") {
            if let ttFound = try? await resolveTikTokNoWatermark(targetURL: url.absoluteString), !ttFound.isEmpty {
                return ttFound
            }
        }

        // 4. Universal Webpage HTML / Script / Meta Video Extractor
        return try await resolveFromPageHTML(url: url)
    }

    private func resolveTikTokNoWatermark(targetURL: String) async throws -> [ResolvedMediaCandidate] {
        guard let encoded = targetURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let apiURL = URL(string: "https://www.tikwm.com/api/?url=\(encoded)&hd=1") else {
            return []
        }
        var req = URLRequest(url: apiURL)
        req.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = json["data"] as? [String: Any] else {
            return []
        }
        let title = (d["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTitle = (title?.isEmpty == false ? title! : "TikTok_Video")
        var results: [ResolvedMediaCandidate] = []
        if let hd = d["hdplay"] as? String, let u = URL(string: hd) {
            results.append(ResolvedMediaCandidate(title: cleanTitle, directURL: u, isVideo: true, qualityLabel: "HD No Watermark"))
        }
        if let play = d["play"] as? String, let u = URL(string: play) {
            results.append(ResolvedMediaCandidate(title: cleanTitle, directURL: u, isVideo: true, qualityLabel: "SD No Watermark"))
        }
        return results
    }

    private func resolveViaCobaltAPI(apiBase: String, targetURL: String) async throws -> [ResolvedMediaCandidate] {
        guard let apiURL = URL(string: apiBase) else { return [] }
        var req = URLRequest(url: apiURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let payload: [String: Any] = ["url": targetURL, "videoQuality": "1080"]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }

        var results: [ResolvedMediaCandidate] = []
        if let direct = json["url"] as? String, let u = URL(string: direct) {
            let name = (json["filename"] as? String) ?? "Downloaded_Media.mp4"
            let isVid = !name.lowercased().hasSuffix(".jpg") && !name.lowercased().hasSuffix(".png")
            results.append(ResolvedMediaCandidate(title: name, directURL: u, isVideo: isVid, qualityLabel: "API HD Stream"))
        } else if let picker = json["picker"] as? [[String: Any]] {
            for (idx, item) in picker.enumerated() {
                if let direct = item["url"] as? String, let u = URL(string: direct) {
                    let isPhoto = (item["type"] as? String) == "photo"
                    results.append(ResolvedMediaCandidate(title: "Item_\(idx + 1)", directURL: u, isVideo: !isPhoto, qualityLabel: isPhoto ? "Photo \(idx + 1)" : "Video \(idx + 1)"))
                }
            }
        }
        return results
    }

    private func resolveFromPageHTML(url: URL) async throws -> [ResolvedMediaCandidate] {
        var req = URLRequest(url: url)
        req.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: req)
        let mime = response.mimeType?.lowercased() ?? ""
        if mime.contains("video") {
            return [ResolvedMediaCandidate(title: url.lastPathComponent, directURL: url, isVideo: true, qualityLabel: "Direct Video")]
        }
        if mime.contains("image") {
            return [ResolvedMediaCandidate(title: url.lastPathComponent, directURL: url, isVideo: false, qualityLabel: "Direct Image")]
        }

        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return []
        }

        let pageTitle = firstRegexMatch(in: html, pattern: #"<title[^>]*>([^<]+)</title>"#) ?? "Downloaded_Video"
        var found: [ResolvedMediaCandidate] = []
        var seen: Set<String> = []

        func add(_ raw: String, label: String, isVideo: Bool) {
            let unescaped = raw
                .replacingOccurrences(of: "\\/", with: "/")
                .replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard unescaped.hasPrefix("http"), !seen.contains(unescaped), let u = URL(string: unescaped) else { return }
            seen.insert(unescaped)
            found.append(ResolvedMediaCandidate(title: pageTitle, directURL: u, isVideo: isVideo, qualityLabel: label))
        }

        // Common HTML5 video script & meta patterns (covers xvideos, xnxx, og:video, generic MP4 players)
        let videoPatterns: [(String, String)] = [
            (#"setVideoUrlHigh\(['"](https?://[^'"]+)['"]\)"#, "High Quality MP4"),
            (#"setVideoUrlLow\(['"](https?://[^'"]+)['"]\)"#, "Standard Quality MP4"),
            (#"property=["']og:video(?::secure_url)?["'][^>]*content=["'](https?://[^"']+)["']"#, "Page Video"),
            (#"content=["'](https?://[^"']+\.mp4[^"']*)["'][^>]*property=["']og:video"#, "Page Video"),
            (#""videoUrl"\s*:\s*"(https?:\\?/\\?/[^"]+\.mp4[^"]*)""#, "HD Stream MP4"),
            (#""contentUrl"\s*:\s*"(https?:\\?/\\?/[^"]+\.mp4[^"]*)""#, "Video MP4"),
            (#"<source[^>]+src=["'](https?://[^"']+\.mp4[^"']*)["']"#, "HTML5 Video"),
            (#"(https?://[^\s"'<>\\]+\.mp4(?:\?[^\s"'<>\\]*)?)"#, "Direct MP4")
        ]

        for (pat, label) in videoPatterns {
            for match in allRegexMatches(in: html, pattern: pat, limit: 4) {
                add(match, label: label, isVideo: true)
            }
        }

        // Fallback to og:image if no video found
        if found.isEmpty {
            if let img = firstRegexMatch(in: html, pattern: #"property=["']og:image["'][^>]*content=["'](https?://[^"']+)["']"#) {
                add(img, label: "Page Image", isVideo: false)
            }
        }

        return found
    }

    private func firstRegexMatch(in text: String, pattern: String) -> String? {
        allRegexMatches(in: text, pattern: pattern, limit: 1).first
    }

    private func allRegexMatches(in text: String, pattern: String, limit: Int) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, options: [], range: range)
        var out: [String] = []
        for m in matches.prefix(limit) {
            let groupIdx = m.numberOfRanges > 1 ? 1 : 0
            if let r = Range(m.range(at: groupIdx), in: text) {
                out.append(String(text[r]))
            }
        }
        return out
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
        let p = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            self.progress = p
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let fm = FileManager.default
        let tempCopy = fm.temporaryDirectory.appendingPathComponent("pb_dl_\(UUID().uuidString).tmp")
        try? fm.removeItem(at: tempCopy)
        let copied = (try? fm.copyItem(at: location, to: tempCopy)) != nil

        Task { @MainActor in
            defer {
                try? fm.removeItem(at: tempCopy)
                self.cancelDownload()
            }
            guard copied, let vault = self.targetVault, let candidate = self.activeCandidate, vault.isUnlocked else {
                self.statusText = "Download failed or vault locked."
                self.isError = true
                return
            }

            do {
                let data = try Data(contentsOf: tempCopy)
                let safeTitle = candidate.title
                    .components(separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty }
                    .prefix(5)
                    .joined(separator: "_")
                let baseName = safeTitle.isEmpty ? "DL_\(Int(Date().timeIntervalSince1970))" : safeTitle

                let imported: Bool
                if candidate.isVideo {
                    imported = try await vault.importVideoDataAsync(data, filename: "\(baseName).mp4")
                } else {
                    imported = try await vault.importImageDataAsync(data, filename: "\(baseName).jpg")
                }
                self.statusText = imported
                    ? "Encrypted & saved to Library (\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)))!"
                    : "Already in Library (duplicate skipped)."
                self.isError = false
            } catch {
                self.statusText = "Save error: \(error.localizedDescription)"
                self.isError = true
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        Task { @MainActor in
            self.statusText = "Download failed: \(error.localizedDescription)"
            self.isError = true
            self.cancelDownload()
        }
    }
}
