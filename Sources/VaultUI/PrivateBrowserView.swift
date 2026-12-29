import SwiftUI
import WebKit

/// Zero-trace incognito browser using WKWebsiteDataStore.nonPersistent().
/// No history, cookies, or cache are ever written to disk.
final class PrivateBrowserModel: NSObject, ObservableObject, WKNavigationDelegate {
    @Published var urlString: String = "https://duckduckgo.com"
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isLoading: Bool = false
    @Published var pageTitle: String = "Private Browser"

    let webView: WKWebView

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        self.webView.navigationDelegate = self
        load(urlString)
    }

    func load(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let target: URL?
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            target = URL(string: trimmed)
        } else if trimmed.contains(".") && !trimmed.contains(" ") {
            target = URL(string: "https://" + trimmed)
        } else {
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            target = URL(string: "https://duckduckgo.com/?q=\(encoded)")
        }
        if let url = target {
            webView.load(URLRequest(url: url))
        }
    }

    func wipeSession() {
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        webView.configuration.websiteDataStore.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        ) {}
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        urlString = webView.url?.absoluteString ?? urlString
        pageTitle = webView.title ?? "Private Browser"
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }
}

private struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct PrivateBrowserView: View {
    @EnvironmentObject var vault: VaultStore
    @StateObject private var model = PrivateBrowserModel()
    @State private var saveStatus: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "eye.slash.fill")
                    .foregroundColor(.purple)
                TextField("Search or enter URL", text: $model.urlString)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onSubmit {
                        model.load(model.urlString)
                    }
                if model.isLoading {
                    ProgressView().scaleEffect(0.8)
                } else {
                    Button {
                        model.webView.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .padding(10)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            if let status = saveStatus {
                Text(status)
                    .font(.caption.weight(.medium))
                    .foregroundColor(.blue)
                    .padding(.bottom, 4)
            }

            WebViewContainer(webView: model.webView)
                .ignoresSafeArea(edges: .bottom)

            HStack(spacing: 28) {
                Button {
                    model.webView.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!model.canGoBack)

                Button {
                    model.webView.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!model.canGoForward)

                Spacer()

                Button {
                    Task { await grabLiveMediaFromPage() }
                } label: {
                    Label("Grab Media", systemImage: "square.and.arrow.down")
                        .font(.caption.weight(.semibold))
                }

                Spacer()

                Button(role: .destructive) {
                    model.wipeSession()
                    saveStatus = "Session & cookies wiped."
                } label: {
                    Image(systemName: "flame.fill")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
        .onDisappear {
            model.wipeSession()
        }
    }

    private func grabLiveMediaFromPage() async {
        saveStatus = "Scanning live page for video/media…"
        let js = """
        (function() {
            var urls = [];
            document.querySelectorAll('video').forEach(function(v) {
                if (v.currentSrc && v.currentSrc.startsWith('http')) urls.push(v.currentSrc);
                if (v.src && v.src.startsWith('http')) urls.push(v.src);
            });
            document.querySelectorAll('video source').forEach(function(s) {
                if (s.src && s.src.startsWith('http')) urls.push(s.src);
            });
            if (window.performance && performance.getEntriesByType) {
                performance.getEntriesByType('resource').forEach(function(r) {
                    if (r.name && r.name.indexOf('.mp4') !== -1) urls.push(r.name);
                });
            }
            return urls;
        })();
        """

        if let found = try? await model.webView.evaluateJavaScript(js) as? [String],
           let firstVideo = found.first(where: { $0.hasPrefix("http") }),
           let videoURL = URL(string: firstVideo) {
            saveStatus = "Found live video! Downloading into encrypted Vault…"
            let candidate = ResolvedMediaCandidate(
                title: model.pageTitle,
                directURL: videoURL,
                isVideo: true,
                qualityLabel: "Live Browser Video"
            )
            MediaDownloaderService.shared.downloadAndEncrypt(candidate, into: vault)
            saveStatus = "Downloading video into Library…"
            return
        }

        await saveCurrentURLMediaToVault()
    }

    private func saveCurrentURLMediaToVault() async {
        guard let url = model.webView.url else { return }
        saveStatus = "Downloading…"
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            let mime = response.mimeType?.lowercased() ?? ""
            let name = url.lastPathComponent.isEmpty ? "WEB_\(Int(Date().timeIntervalSince1970))" : url.lastPathComponent
            if mime.contains("pdf") || name.lowercased().hasSuffix(".pdf") {
                _ = try await vault.importDocumentDataAsync(data, filename: name.hasSuffix(".pdf") ? name : "\(name).pdf")
                saveStatus = "PDF encrypted & saved to Docs."
            } else if mime.contains("image") {
                _ = try await vault.importImageDataAsync(data, filename: name)
                saveStatus = "Image encrypted & saved to Library."
            } else {
                // Save web page snapshot as encrypted note bookmark
                vault.addNote(title: model.pageTitle, body: url.absoluteString)
                saveStatus = "Saved page link to Encrypted Notes."
            }
        } catch {
            saveStatus = "Download failed: \(error.localizedDescription)"
        }
    }
}
