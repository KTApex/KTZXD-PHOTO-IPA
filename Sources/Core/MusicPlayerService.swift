import Foundation
import AVFoundation
import MediaPlayer

enum MusicRepeatMode: String, CaseIterable {
    case off = "Off"
    case all = "All"
    case one = "One"

    var icon: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    var next: MusicRepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

@MainActor
final class MusicPlayerService: NSObject, ObservableObject {
    static let shared = MusicPlayerService()

    @Published var currentTrack: VaultMusicTrack? = nil
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isShuffle: Bool = false
    @Published var repeatMode: MusicRepeatMode = .all
    @Published var sleepTimerMinutesRemaining: Int = 0

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var sleepTimer: Timer?
    private var activeTempURL: URL?
    private var queue: [VaultMusicTrack] = []
    private weak var activeVault: VaultStore?

    override private init() {
        super.init()
        configureRemoteCommands()
    }

    func activateBackgroundAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }

    func play(track: VaultMusicTrack, in list: [VaultMusicTrack], vault: VaultStore) {
        self.queue = list
        self.activeVault = vault
        activateBackgroundAudioSession()

        Task {
            guard let tempURL = await vault.temporaryMusicURLAsync(for: track) else { return }
            self.cleanupCurrentPlayer()

            self.activeTempURL = tempURL
            self.currentTrack = track
            let item = AVPlayerItem(url: tempURL)
            let p = AVPlayer(playerItem: item)
            self.player = p

            self.duration = track.duration > 0 ? track.duration : 0
            self.currentTime = 0

            let interval = CMTime(seconds: 0.4, preferredTimescale: 600)
            self.timeObserver = p.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
                Task { @MainActor in
                    guard let self = self else { return }
                    let secs = CMTimeGetSeconds(cmTime)
                    if secs.isFinite { self.currentTime = secs }
                    if let d = self.player?.currentItem?.duration, d.isNumeric {
                        let durSecs = CMTimeGetSeconds(d)
                        if durSecs.isFinite && durSecs > 0 { self.duration = durSecs }
                    }
                    self.updateNowPlayingInfo()
                }
            }

            self.endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.handleTrackEnded()
                }
            }

            p.play()
            self.isPlaying = true
            self.updateNowPlayingInfo()
        }
    }

    func togglePlayPause() {
        guard let p = player else { return }
        if isPlaying {
            p.pause()
            isPlaying = false
        } else {
            activateBackgroundAudioSession()
            p.play()
            isPlaying = true
        }
        updateNowPlayingInfo()
    }

    func seek(to seconds: Double) {
        guard let p = player else { return }
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        p.seek(to: target)
        currentTime = seconds
        updateNowPlayingInfo()
    }

    func nextTrack() {
        guard let current = currentTrack, !queue.isEmpty, let vault = activeVault else { return }
        if isShuffle && queue.count > 1 {
            let others = queue.filter { $0.id != current.id }
            if let pick = others.randomElement() {
                play(track: pick, in: queue, vault: vault)
            }
            return
        }
        if let idx = queue.firstIndex(where: { $0.id == current.id }) {
            let nextIdx = (idx + 1) % queue.count
            play(track: queue[nextIdx], in: queue, vault: vault)
        }
    }

    func previousTrack() {
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        guard let current = currentTrack, !queue.isEmpty, let vault = activeVault else { return }
        if let idx = queue.firstIndex(where: { $0.id == current.id }) {
            let prevIdx = (idx - 1 + queue.count) % queue.count
            play(track: queue[prevIdx], in: queue, vault: vault)
        }
    }

    func setSleepTimer(minutes: Int) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepTimerMinutesRemaining = minutes
        guard minutes > 0 else { return }
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.sleepTimerMinutesRemaining -= 1
                if self.sleepTimerMinutesRemaining <= 0 {
                    self.sleepTimer?.invalidate()
                    self.sleepTimer = nil
                    self.player?.pause()
                    self.isPlaying = false
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    func stopAndClear() {
        cleanupCurrentPlayer()
        currentTrack = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func handleTrackEnded() {
        switch repeatMode {
        case .one:
            seek(to: 0)
            player?.play()
            isPlaying = true
        case .all:
            nextTrack()
        case .off:
            if let current = currentTrack, let idx = queue.firstIndex(where: { $0.id == current.id }), idx + 1 < queue.count {
                nextTrack()
            } else {
                isPlaying = false
                seek(to: 0)
            }
        }
    }

    private func cleanupCurrentPlayer() {
        if let obs = timeObserver {
            player?.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }
        player?.pause()
        player = nil
        if let temp = activeTempURL {
            try? FileManager.default.removeItem(at: temp)
            activeTempURL = nil
        }
    }

    private func configureRemoteCommands() {
        let cmd = MPRemoteCommandCenter.shared()
        cmd.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        cmd.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        cmd.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }
        cmd.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
