import SwiftUI
import WebKit
import UniformTypeIdentifiers
import UIKit

// MARK: - Embedded YouTube Music WebView with Screen-Off Background Play

final class YTMusicWebModel: NSObject, ObservableObject, WKNavigationDelegate {
    @Published var isLoading: Bool = false
    @Published var canGoBack: Bool = false
    let webView: WKWebView

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // Keep YT Music login session
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        // Keep YouTube Music playing when iPhone screen locks or app enters background
        let bgScriptSource = """
        (function() {
            Object.defineProperty(document, 'hidden', { get: function() { return false; }, configurable: true });
            Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; }, configurable: true });
            document.addEventListener('visibilitychange', function(e) { e.stopImmediatePropagation(); }, true);
            window.addEventListener('pagehide', function(e) { e.stopImmediatePropagation(); }, true);
        })();
        """
        let userScript = WKUserScript(source: bgScriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        config.userContentController.addUserScript(userScript)

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        self.webView = wv
        super.init()
        wv.navigationDelegate = self
        if let url = URL(string: "https://music.youtube.com") {
            wv.load(URLRequest(url: url))
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        canGoBack = webView.canGoBack
    }
}

private struct YTMusicWebContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// MARK: - Audio File Picker (.mp3, .m4a, .wav, .flac, .aac)

struct MusicFilePicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio, .mp3, .mpeg4Audio, .wav], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: MusicFilePicker
        init(_ parent: MusicFilePicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            parent.onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}

// MARK: - Main Vault Music View (Offline Encrypted Vault + Background YT Music)

struct VaultMusicView: View {
    @EnvironmentObject var vault: VaultStore
    @ObservedObject private var player = MusicPlayerService.shared
    @ObservedObject private var theme = LiquidThemeManager.shared
    @StateObject private var ytModel = YTMusicWebModel()

    @State private var mode: Int = 0 // 0 = Offline Vault, 1 = YT Music
    @State private var selectedPlaylistId: UUID? = nil
    @State private var showFilePicker: Bool = false
    @State private var showNewPlaylistAlert: Bool = false
    @State private var newPlaylistName: String = ""
    @State private var statusBanner: String? = nil

    private var visibleTracks: [VaultMusicTrack] {
        guard let pid = selectedPlaylistId else { return vault.manifest.musicTracks }
        return vault.manifest.musicTracks.filter { $0.playlistIds.contains(pid) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Music Mode", selection: $mode) {
                Text("Offline Vault (\(vault.manifest.musicTracks.count))").tag(0)
                Text("YT Music (Online)").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)

            if mode == 0 {
                offlineVaultView
            } else {
                ytMusicOnlineView
            }
        }
        .sheet(isPresented: $showFilePicker) {
            MusicFilePicker(
                onPick: { urls in
                    showFilePicker = false
                    importAudioFiles(urls)
                },
                onCancel: {
                    showFilePicker = false
                }
            )
        }
        .alert("New Playlist", isPresented: $showNewPlaylistAlert) {
            TextField("Playlist Name", text: $newPlaylistName)
            Button("Cancel", role: .cancel) { newPlaylistName = "" }
            Button("Create") {
                vault.createPlaylist(name: newPlaylistName)
                newPlaylistName = ""
            }
        }
    }

    // MARK: - Offline Encrypted Music Vault

    private var offlineVaultView: some View {
        VStack(spacing: 0) {
            if let banner = statusBanner {
                Text(banner)
                    .font(.caption.weight(.medium))
                    .foregroundColor(theme.accent.primary)
                    .padding(.bottom, 4)
            }

            // Liquid Glass Now Playing Card
            if let track = player.currentTrack {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                            Image(systemName: "music.note")
                                .font(.title2.weight(.bold))
                                .foregroundColor(.white)
                        }
                        .frame(width: 48, height: 48)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.subheadline.weight(.bold))
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()

                        Menu {
                            Button("Sleep Timer: Off") { player.setSleepTimer(minutes: 0) }
                            Button("15 Minutes") { player.setSleepTimer(minutes: 15) }
                            Button("30 Minutes") { player.setSleepTimer(minutes: 30) }
                            Button("60 Minutes") { player.setSleepTimer(minutes: 60) }
                        } label: {
                            Image(systemName: player.sleepTimerMinutesRemaining > 0 ? "moon.zzz.fill" : "moon.zzz")
                                .foregroundColor(player.sleepTimerMinutesRemaining > 0 ? theme.accent.primary : .secondary)
                        }
                    }

                    // Seek Bar
                    VStack(spacing: 2) {
                        Slider(
                            value: Binding(
                                get: { player.currentTime },
                                set: { player.seek(to: $0) }
                            ),
                            in: 0...max(1, player.duration)
                        )
                        .tint(theme.accent.primary)

                        HStack {
                            Text(formatTime(player.currentTime))
                            Spacer()
                            Text(formatTime(player.duration))
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.secondary)
                    }

                    // Controls: Shuffle, Prev, Play/Pause, Next, Repeat
                    HStack(spacing: 26) {
                        Button {
                            player.isShuffle.toggle()
                        } label: {
                            Image(systemName: "shuffle")
                                .foregroundColor(player.isShuffle ? theme.accent.primary : .secondary)
                        }

                        Button { player.previousTrack() } label: {
                            Image(systemName: "backward.fill").font(.title3)
                        }

                        Button { player.togglePlayPause() } label: {
                            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 42))
                                .foregroundStyle(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                        }

                        Button { player.nextTrack() } label: {
                            Image(systemName: "forward.fill").font(.title3)
                        }

                        Button {
                            player.repeatMode = player.repeatMode.next
                        } label: {
                            Image(systemName: player.repeatMode.icon)
                                .foregroundColor(player.repeatMode == .off ? .secondary : theme.accent.primary)
                        }
                    }
                    .foregroundColor(.primary)
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 20)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }

            // Playlists Horizontal Bar + Import Button
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    playlistPill("All Tracks", id: nil)
                    ForEach(vault.manifest.playlists) { pl in
                        playlistPill(pl.name, id: pl.id)
                            .contextMenu {
                                Button(role: .destructive) {
                                    if selectedPlaylistId == pl.id { selectedPlaylistId = nil }
                                    vault.deletePlaylist(pl)
                                } label: {
                                    Label("Delete Playlist", systemImage: "trash")
                                }
                            }
                    }
                    Button {
                        showNewPlaylistAlert = true
                    } label: {
                        Label("Playlist", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        showFilePicker = true
                    } label: {
                        Label("Import Audio", systemImage: "square.and.arrow.down")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .leading, endPoint: .trailing))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }

            if visibleTracks.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 44))
                        .foregroundColor(.secondary)
                    Text("No Encrypted Music Yet")
                        .font(.headline)
                    Text("Import .mp3, .m4a, .wav, or .flac files from iPhone Files or upload via Wi-Fi Local Transfer.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    Button("Import Audio Files") { showFilePicker = true }
                        .buttonStyle(.borderedProminent)
                }
                Spacer()
            } else {
                List {
                    ForEach(visibleTracks) { track in
                        let isCurrent = player.currentTrack?.id == track.id
                        Button {
                            player.play(track: track, in: visibleTracks, vault: vault)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isCurrent && player.isPlaying ? "waveform" : "music.note")
                                    .foregroundColor(isCurrent ? theme.accent.primary : .secondary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.subheadline.weight(isCurrent ? .bold : .medium))
                                        .foregroundColor(isCurrent ? theme.accent.primary : .primary)
                                        .lineLimit(1)
                                    Text("\(track.artist) • \(formatTime(track.duration))")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(track.fileExtension.uppercased())
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .contextMenu {
                            if !vault.manifest.playlists.isEmpty {
                                Menu("Add to Playlist") {
                                    ForEach(vault.manifest.playlists) { pl in
                                        Button(pl.name) {
                                            vault.addTrack(track, to: pl)
                                            statusBanner = "Added to \(pl.name)"
                                        }
                                    }
                                }
                            }
                            Button(role: .destructive) {
                                if isCurrent { player.stopAndClear() }
                                vault.deleteMusicTrack(track)
                            } label: {
                                Label("Delete Track", systemImage: "trash")
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                if isCurrent { player.stopAndClear() }
                                vault.deleteMusicTrack(track)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - Embedded YouTube Music (Background Play Enabled)

    private var ytMusicOnlineView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    ytModel.webView.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!ytModel.canGoBack)

                Text("YouTube Music • Background Play ON")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)

                Spacer()

                if ytModel.isLoading {
                    ProgressView().scaleEffect(0.75)
                }

                Button {
                    ytModel.webView.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial)

            YTMusicWebContainer(webView: ytModel.webView)
                .onAppear {
                    player.activateBackgroundAudioSession()
                }
        }
    }

    private func playlistPill(_ title: String, id: UUID?) -> some View {
        let active = selectedPlaylistId == id
        return Button {
            selectedPlaylistId = id
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? theme.accent.primary : Color(.secondarySystemBackground))
                .foregroundColor(active ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func importAudioFiles(_ urls: [URL]) {
        Task {
            var added = 0
            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                defer {
                    if accessed { url.stopAccessingSecurityScopedResource() }
                    try? FileManager.default.removeItem(at: url)
                }
                if let data = try? Data(contentsOf: url) {
                    if (try? await vault.importMusicDataAsync(data, filename: url.lastPathComponent, playlistId: selectedPlaylistId)) == true {
                        added += 1
                    }
                }
            }
            statusBanner = added > 0 ? "Encrypted & imported \(added) track(s)." : "No new tracks imported."
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
