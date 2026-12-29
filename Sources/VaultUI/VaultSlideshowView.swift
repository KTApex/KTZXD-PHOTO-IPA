import SwiftUI

struct VaultSlideshowView: View {
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) private var dismiss

    let items: [VaultItem]

    @State private var queue: [VaultItem] = []
    @State private var currentIndex: Int = 0
    @State private var currentImage: UIImage? = nil
    @State private var isPlaying: Bool = true
    @State private var showControls: Bool = false
    @State private var kenBurnsZoom: Bool = false

    @State private var interval: Double = 4.0
    @State private var transitionStyle: SlideshowTransition = .kenBurns
    @State private var shuffleEnabled: Bool = false
    @State private var loopEnabled: Bool = true
    @State private var showDateOverlay: Bool = true
    @State private var timer: Timer? = nil

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let image = currentImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(transitionStyle == .kenBurns ? (kenBurnsZoom ? 1.12 : 1.0) : 1.0)
                    .id(currentIndex)
                    .transition(activeTransition)
                    .animation(
                        transitionStyle == .kenBurns
                            ? .easeInOut(duration: interval)
                            : .easeInOut(duration: 0.6),
                        value: kenBurnsZoom
                    )
                    .animation(.easeInOut(duration: 0.55), value: currentIndex)
            } else {
                ProgressView().tint(.white)
            }

            if showDateOverlay && !showControls && queue.indices.contains(currentIndex) {
                let item = queue[currentIndex]
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.createdAt.formatted(date: .long, time: .omitted))
                        .font(.subheadline.weight(.semibold))
                    if !item.caption.isEmpty {
                        Text(item.caption)
                            .font(.caption)
                            .opacity(0.85)
                    }
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(20)
            }

            if showControls {
                VStack {
                    HStack {
                        Button {
                            stopTimer()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.headline)
                                .foregroundColor(.white)
                                .padding(10)
                                .background(Color.black.opacity(0.6))
                                .clipShape(Circle())
                        }
                        Spacer()
                        Text("\(currentIndex + 1) / \(max(1, queue.count))")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundColor(.white)
                        Spacer()
                        Menu {
                            Picker("Transition", selection: $transitionStyle) {
                                ForEach(SlideshowTransition.allCases) { style in
                                    Text(style.rawValue).tag(style)
                                }
                            }
                            Picker("Speed", selection: $interval) {
                                Text("Fast (2s)").tag(2.0)
                                Text("Medium (4s)").tag(4.0)
                                Text("Slow (6s)").tag(6.0)
                            }
                            Toggle("Shuffle", isOn: $shuffleEnabled)
                            Toggle("Loop", isOn: $loopEnabled)
                            Toggle("Date & Caption Overlay", isOn: $showDateOverlay)
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.headline)
                                .foregroundColor(.white)
                                .padding(10)
                                .background(Color.black.opacity(0.6))
                                .clipShape(Circle())
                        }
                    }
                    .padding()

                    Spacer()

                    HStack(spacing: 36) {
                        Button {
                            stepBackward()
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.title2)
                        }

                        Button {
                            isPlaying.toggle()
                            if isPlaying { startTimer() } else { stopTimer() }
                        } label: {
                            Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 52))
                        }

                        Button {
                            stepForward()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.title2)
                        }
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.bottom, 28)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                showControls.toggle()
            }
        }
        .onAppear {
            interval = vault.manifest.settings.slideshowInterval
            transitionStyle = vault.manifest.settings.slideshowTransition
            shuffleEnabled = vault.manifest.settings.slideshowShuffle
            loopEnabled = vault.manifest.settings.slideshowLoop
            showDateOverlay = vault.manifest.settings.slideshowShowDateOverlay
            rebuildQueue()
            loadCurrentImageAsync()
            startTimer()
        }
        .onDisappear {
            stopTimer()
            currentImage = nil
        }
        .onChange(of: interval) { _ in
            if isPlaying { startTimer() }
        }
        .onChange(of: shuffleEnabled) { _ in
            rebuildQueue()
            currentIndex = 0
            loadCurrentImageAsync()
        }
    }

    private var activeTransition: AnyTransition {
        switch transitionStyle {
        case .crossFade, .kenBurns:
            return .opacity
        case .slide:
            return .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading))
        }
    }

    private func rebuildQueue() {
        queue = shuffleEnabled ? items.shuffled() : items
    }

    private func loadCurrentImageAsync() {
        guard queue.indices.contains(currentIndex) else { return }
        let targetItem = queue[currentIndex]
        kenBurnsZoom = false

        Task {
            let decoded = await vault.loadFullImageAsync(for: targetItem)
            currentImage = decoded
            vault.prefetchNeighbors(around: targetItem.id, in: queue)
            if transitionStyle == .kenBurns {
                try? await Task.sleep(nanoseconds: 50_000_000)
                kenBurnsZoom = true
            }
        }
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            Task { @MainActor in
                stepForward()
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func stepForward() {
        guard !queue.isEmpty else { return }
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            loadCurrentImageAsync()
        } else if loopEnabled {
            currentIndex = 0
            loadCurrentImageAsync()
        } else {
            isPlaying = false
            stopTimer()
        }
    }

    private func stepBackward() {
        guard !queue.isEmpty else { return }
        currentIndex = (currentIndex - 1 + queue.count) % queue.count
        loadCurrentImageAsync()
    }
}
