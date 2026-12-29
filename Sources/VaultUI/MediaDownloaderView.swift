import SwiftUI

struct MediaDownloaderView: View {
    @EnvironmentObject var vault: VaultStore
    @ObservedObject private var dl = MediaDownloaderService.shared
    @ObservedObject private var theme = LiquidThemeManager.shared

    @State private var urlInput: String = ""
    @State private var showAPISettings: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // URL Input Card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.title2)
                            .foregroundStyle(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Private Media Downloader")
                                .font(.headline)
                            Text("Downloads directly into AES-256 Vault (never touches Photos)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button {
                            showAPISettings.toggle()
                        } label: {
                            Image(systemName: "gearshape")
                                .foregroundColor(.secondary)
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("Paste TikTok, IG, YT, or video URL…", text: $urlInput)
                            .autocorrectionDisabled(true)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .padding(10)
                            .background(.ultraThinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Button {
                            if let pasted = UIPasteboard.general.string {
                                urlInput = pasted
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                                .padding(10)
                                .background(.ultraThinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }

                    Button {
                        Task { await dl.resolve(urlString: urlInput) }
                    } label: {
                        HStack {
                            if dl.isResolving {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "magnifyingglass")
                            }
                            Text(dl.isResolving ? "Finding Media…" : "Find Downloadable Media")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .leading, endPoint: .trailing))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                    }
                    .disabled(dl.isResolving || dl.isDownloading || urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if showAPISettings {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Optional Cobalt / yt-dlp API Endpoint (for YT / IG):")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary)
                            TextField("https://your-cobalt-instance.example/", text: $dl.customCobaltEndpoint)
                                .autocorrectionDisabled(true)
                                .textInputAutocapitalization(.never)
                                .keyboardType(.URL)
                                .font(.caption)
                                .padding(8)
                                .background(.ultraThinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 20)

                // Active Download Progress
                if dl.isDownloading {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Downloading & Encrypting…")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(Int(dl.progress * 100))%")
                                .font(.caption.monospacedDigit())
                        }
                        ProgressView(value: dl.progress)
                            .tint(theme.accent.primary)
                        Button("Cancel", role: .destructive) {
                            dl.cancelDownload()
                        }
                        .font(.caption)
                    }
                    .padding(16)
                    .liquidGlassCard(cornerRadius: 18)
                }

                // Status Message
                if let status = dl.statusText {
                    Text(status)
                        .font(.caption.weight(.medium))
                        .foregroundColor(dl.isError ? .red : .green)
                        .padding(.horizontal, 6)
                }

                // Resolved Candidates
                if !dl.candidates.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Available Streams")
                            .font(.headline)
                            .padding(.horizontal, 4)

                        ForEach(dl.candidates) { item in
                            HStack(spacing: 12) {
                                Image(systemName: item.isVideo ? "video.fill" : "photo.fill")
                                    .foregroundColor(theme.accent.primary)
                                    .frame(width: 32, height: 32)
                                    .background(theme.accent.primary.opacity(0.15))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.qualityLabel)
                                        .font(.subheadline.weight(.semibold))
                                    Text(item.title)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Button {
                                    dl.downloadAndEncrypt(item, into: vault)
                                } label: {
                                    Text("Save")
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .leading, endPoint: .trailing))
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                }
                                .disabled(dl.isDownloading)
                            }
                            .padding(12)
                            .liquidGlassCard(cornerRadius: 16)
                        }
                    }
                }

                // Pro Tip Card
                VStack(alignment: .leading, spacing: 6) {
                    Label("Pro Tip for Protected Video Sites", systemImage: "lightbulb.fill")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.orange)
                    Text("• TikTok links automatically resolve No-Watermark HD.\n• For JS-protected video sites, open them in Vault+ → Browser, tap Play, then tap 'Grab Media' to save the live stream directly into your encrypted Library.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 16)
            }
            .padding()
        }
    }
}
