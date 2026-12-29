import SwiftUI
import AVFoundation

@MainActor
final class VoiceMemoController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isRecording: Bool = false
    @Published var recordingSeconds: Double = 0
    @Published var playingMemoId: UUID? = nil
    @Published var errorMessage: String? = nil

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var activeTempPlayURL: URL?
    private var recordingURL: URL?
    private var timer: Timer?

    func startRecording() {
        errorMessage = nil
        let session = AVAudioSession.sharedInstance()
        session.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self = self else { return }
                guard granted else {
                    self.errorMessage = "Microphone permission denied."
                    return
                }
                do {
                    try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                    try session.setActive(true)
                    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("pb_rec_\(UUID().uuidString).m4a")
                    let settings: [String: Any] = [
                        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                        AVSampleRateKey: 44100,
                        AVNumberOfChannelsKey: 1,
                        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
                    ]
                    let rec = try AVAudioRecorder(url: temp, settings: settings)
                    rec.record()
                    self.recorder = rec
                    self.recordingURL = temp
                    self.recordingSeconds = 0
                    self.isRecording = true
                    self.timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
                        Task { @MainActor in
                            self.recordingSeconds = self.recorder?.currentTime ?? self.recordingSeconds
                        }
                    }
                } catch {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func stopRecording(title: String, vault: VaultStore) {
        timer?.invalidate()
        timer = nil
        let dur = recorder?.currentTime ?? recordingSeconds
        recorder?.stop()
        recorder = nil
        isRecording = false

        guard let url = recordingURL else { return }
        recordingURL = nil

        Task {
            defer { try? FileManager.default.removeItem(at: url) }
            do {
                try await vault.importVoiceMemoAsync(from: url, title: title, duration: dur)
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func togglePlay(_ memo: VaultVoiceMemo, vault: VaultStore) {
        if playingMemoId == memo.id {
            stopPlayback()
            return
        }
        stopPlayback()
        Task {
            guard let url = await vault.temporaryAudioURLAsync(for: memo) else { return }
            do {
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                try AVAudioSession.sharedInstance().setActive(true)
                let p = try AVAudioPlayer(contentsOf: url)
                p.delegate = self
                p.play()
                self.player = p
                self.activeTempPlayURL = url
                self.playingMemoId = memo.id
            } catch {
                try? FileManager.default.removeItem(at: url)
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        playingMemoId = nil
        if let temp = activeTempPlayURL {
            try? FileManager.default.removeItem(at: temp)
            activeTempPlayURL = nil
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.stopPlayback()
        }
    }
}

struct VaultVoiceMemosView: View {
    @EnvironmentObject var vault: VaultStore
    @StateObject private var controller = VoiceMemoController()
    @State private var memoTitle: String = ""

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                TextField("Recording title (optional)", text: $memoTitle)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal)

                if controller.isRecording {
                    Text(formatDuration(controller.recordingSeconds))
                        .font(.title2.monospacedDigit().weight(.bold))
                        .foregroundColor(.red)
                }

                Button {
                    if controller.isRecording {
                        let name = memoTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        controller.stopRecording(title: name.isEmpty ? "Memo \(Date().formatted(date: .abbreviated, time: .shortened))" : name, vault: vault)
                        memoTitle = ""
                    } else {
                        controller.startRecording()
                    }
                } label: {
                    HStack {
                        Image(systemName: controller.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                            .font(.title2)
                        Text(controller.isRecording ? "Stop & Encrypt Memo" : "Record Encrypted Voice Memo")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(controller.isRecording ? Color.red : Color.blue)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal)

                if let err = controller.errorMessage {
                    Text(err).font(.caption).foregroundColor(.red)
                }
            }
            .padding(.vertical, 10)

            if vault.manifest.voiceMemos.isEmpty {
                Spacer()
                Text("No Encrypted Voice Memos")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(vault.manifest.voiceMemos) { memo in
                        HStack {
                            Button {
                                controller.togglePlay(memo, vault: vault)
                            } label: {
                                Image(systemName: controller.playingMemoId == memo.id ? "stop.circle.fill" : "play.circle.fill")
                                    .font(.title2)
                                    .foregroundColor(.blue)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(memo.title)
                                    .font(.headline)
                                Text("\(formatDuration(memo.duration)) • \(ByteCountFormatter.string(fromByteCount: memo.byteSize, countStyle: .file))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(memo.createdAt.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                if controller.playingMemoId == memo.id { controller.stopPlayback() }
                                vault.deleteVoiceMemo(memo)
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
        .onDisappear {
            controller.stopPlayback()
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
