import SwiftUI
import AVKit

struct VaultMediaViewerView: View {
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) private var dismiss

    let items: [VaultItem]
    let initialItem: VaultItem
    let onStartSlideshow: () -> Void

    @State private var currentId: UUID
    @State private var showChrome: Bool = true
    @State private var showInfoSheet: Bool = false
    @State private var toastText: String? = nil
    @State private var dragDismissOffset: CGFloat = 0

    init(items: [VaultItem], initialItem: VaultItem, onStartSlideshow: @escaping () -> Void) {
        self.items = items
        self.initialItem = initialItem
        self.onStartSlideshow = onStartSlideshow
        _currentId = State(initialValue: initialItem.id)
    }

    private var currentItem: VaultItem? {
        vault.manifest.items.first(where: { $0.id == currentId }) ?? items.first(where: { $0.id == currentId })
    }

    private var backgroundOpacity: Double {
        max(0.25, 1.0 - Double(abs(dragDismissOffset) / 300.0))
    }

    var body: some View {
        ZStack {
            Color.black
                .opacity(backgroundOpacity)
                .ignoresSafeArea()

            TabView(selection: $currentId) {
                ForEach(items) { item in
                    MediaPageView(
                        item: item,
                        showChrome: showChrome,
                        onToggleChrome: {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showChrome.toggle()
                            }
                        },
                        onVerticalDragChanged: { dy in
                            dragDismissOffset = dy
                        },
                        onVerticalDragEnded: { dy in
                            if dy > 110 {
                                dismiss()
                            } else {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    dragDismissOffset = 0
                                }
                            }
                        }
                    )
                    .environmentObject(vault)
                    .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .offset(y: dragDismissOffset)
            .ignoresSafeArea()
            .onAppear {
                vault.prefetchNeighbors(around: currentId, in: items)
            }
            .onChange(of: currentId) { newId in
                vault.prefetchNeighbors(around: newId, in: items)
            }

            if showChrome && dragDismissOffset == 0 {
                VStack(spacing: 0) {
                    topBar
                    Spacer()
                    if let toast = toastText {
                        Text(toast)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.75))
                            .clipShape(Capsule())
                            .padding(.bottom, 8)
                    }
                    if items.count > 1 && currentItem?.mediaType != .video {
                        scrubberStrip
                    }
                    bottomBar
                }
            }
        }
        .sheet(isPresented: $showInfoSheet) {
            if let item = currentItem {
                MediaInfoSheet(item: item)
                    .environmentObject(vault)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - iPhone Photos Style Bottom Thumbnail Scrubber

    private var scrubberStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 4) {
                    ForEach(items) { item in
                        ScrubberThumbCell(item: item, isCurrent: item.id == currentId)
                            .id(item.id)
                            .onTapGesture {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                currentId = item.id
                            }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .frame(height: 56)
            .background(Color.black.opacity(0.45))
            .onChange(of: currentId) { newId in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(newId, anchor: .center)
                }
            }
            .onAppear {
                proxy.scrollTo(currentId, anchor: .center)
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title3.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(10)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Circle())
            }
            Spacer()
            if let item = currentItem {
                Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
            }
            Spacer()
            Button {
                onStartSlideshow()
            } label: {
                Image(systemName: "play.rectangle.fill")
                    .font(.title3)
                    .foregroundColor(.white)
                    .padding(10)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private var bottomBar: some View {
        HStack {
            Button {
                guard let item = currentItem else { return }
                Task {
                    let count = await vault.exportToSystemPhotos([item])
                    toastText = count > 0 ? "Exported to iPhone Photos" : "Export failed"
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
            }

            Spacer()

            Button {
                guard let item = currentItem else { return }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                vault.toggleFavorite(item)
            } label: {
                Image(systemName: (currentItem?.isFavorite ?? false) ? "heart.fill" : "heart")
                    .foregroundColor((currentItem?.isFavorite ?? false) ? .pink : .white)
            }

            Spacer()

            Button {
                showInfoSheet = true
            } label: {
                Image(systemName: "info.circle")
            }

            Spacer()

            Button {
                guard let item = currentItem else { return }
                vault.softDelete([item.id])
                dismiss()
            } label: {
                Image(systemName: "trash")
            }
        }
        .font(.title3)
        .foregroundColor(.white)
        .padding(.horizontal, 32)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial.opacity(0.85))
    }
}

private struct ScrubberThumbCell: View {
    @EnvironmentObject var vault: VaultStore
    let item: VaultItem
    let isCurrent: Bool
    @State private var thumb: UIImage? = nil

    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(width: isCurrent ? 44 : 30, height: 42)
            .overlay {
                if let img = thumb ?? vault.cachedThumbnail(for: item.id) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(isCurrent ? Color.white : Color.clear, lineWidth: 2)
            )
            .animation(.easeOut(duration: 0.15), value: isCurrent)
            .task(id: item.id) {
                if let cached = vault.cachedThumbnail(for: item.id) {
                    thumb = cached
                } else {
                    thumb = await vault.loadThumbnailAsync(for: item)
                }
            }
    }
}

private struct MediaPageView: View {
    @EnvironmentObject var vault: VaultStore
    let item: VaultItem
    let showChrome: Bool
    let onToggleChrome: () -> Void
    let onVerticalDragChanged: (CGFloat) -> Void
    let onVerticalDragEnded: (CGFloat) -> Void

    @State private var fullImage: UIImage? = nil
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var player: AVPlayer? = nil
    @State private var tempVideoURL: URL? = nil

    var body: some View {
        Group {
            if item.mediaType == .photo {
                if let displayImg = fullImage ?? vault.cachedFullImage(for: item.id) ?? vault.cachedThumbnail(for: item.id) {
                    Image(uiImage: displayImg)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .offset(offset)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    scale = min(max(1.0, lastScale * value), 5.0)
                                }
                                .onEnded { _ in
                                    if scale < 1.08 {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                            scale = 1.0
                                            lastScale = 1.0
                                            offset = .zero
                                            lastOffset = .zero
                                        }
                                    } else {
                                        lastScale = scale
                                    }
                                }
                        )
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 12)
                                .onChanged { value in
                                    if scale > 1.02 {
                                        offset = CGSize(
                                            width: lastOffset.width + value.translation.width,
                                            height: lastOffset.height + value.translation.height
                                        )
                                    } else if value.translation.height > 15 && abs(value.translation.height) > abs(value.translation.width) * 1.4 {
                                        onVerticalDragChanged(value.translation.height)
                                    }
                                }
                                .onEnded { value in
                                    if scale > 1.02 {
                                        lastOffset = offset
                                    } else {
                                        onVerticalDragEnded(value.translation.height)
                                    }
                                }
                        )
                        .onTapGesture(count: 2) {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                if scale > 1.02 {
                                    scale = 1.0
                                    lastScale = 1.0
                                    offset = .zero
                                    lastOffset = .zero
                                } else {
                                    scale = 2.6
                                    lastScale = 2.6
                                }
                            }
                        }
                        .onTapGesture(count: 1) {
                            onToggleChrome()
                        }
                } else {
                    ProgressView().tint(.white)
                }
            } else {
                if let player = player {
                    VideoPlayer(player: player)
                        .padding(.top, showChrome ? 58 : 0)
                        .padding(.bottom, showChrome ? 62 : 0)
                } else {
                    ProgressView().tint(.white)
                }
            }
        }
        .task(id: item.id) {
            if item.mediaType == .photo {
                fullImage = await vault.loadFullImageAsync(for: item)
            } else if let url = await vault.temporaryVideoURLAsync(for: item) {
                tempVideoURL = url
                player = AVPlayer(url: url)
            }
        }
        .onDisappear {
            player?.pause()
            player = nil
            vault.wipeTemporaryVideo(at: tempVideoURL)
            tempVideoURL = nil
            fullImage = nil
            scale = 1.0
            lastScale = 1.0
            offset = .zero
            lastOffset = .zero
        }
    }
}

private struct MediaInfoSheet: View {
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) private var dismiss
    let item: VaultItem

    @State private var captionText: String = ""
    @State private var tagsText: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Caption & Tags") {
                    TextField("Add a caption…", text: $captionText)
                    TextField("Tags (e.g. #id, #receipt, #trip)", text: $tagsText)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                    Button("Save Caption & Tags") {
                        vault.updateCaptionAndTags(for: item.id, caption: captionText, rawTags: tagsText)
                        dismiss()
                    }
                }
                Section("File Metadata") {
                    LabeledContent("Filename", value: item.originalFilename)
                    LabeledContent("Type", value: item.mediaType.rawValue.capitalized)
                    LabeledContent("Dimensions", value: "\(item.width) × \(item.height)")
                    LabeledContent("Encrypted Size", value: ByteCountFormatter.string(fromByteCount: item.byteSize, countStyle: .file))
                    LabeledContent("Imported", value: item.importedAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("SHA-256", value: String(item.sha256.prefix(16)) + "…")
                }
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                captionText = item.caption
                tagsText = item.tags.joined(separator: " ")
            }
        }
    }
}
