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

    init(items: [VaultItem], initialItem: VaultItem, onStartSlideshow: @escaping () -> Void) {
        self.items = items
        self.initialItem = initialItem
        self.onStartSlideshow = onStartSlideshow
        _currentId = State(initialValue: initialItem.id)
    }

    private var currentItem: VaultItem? {
        vault.manifest.items.first(where: { $0.id == currentId }) ?? items.first(where: { $0.id == currentId })
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentId) {
                ForEach(items) { item in
                    MediaPageView(item: item)
                        .environmentObject(vault)
                        .tag(item.id)
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showChrome.toggle()
                            }
                        }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            if showChrome {
                VStack {
                    topBar
                    Spacer()
                    if let toast = toastText {
                        Text(toast)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.7))
                            .clipShape(Capsule())
                            .padding(.bottom, 8)
                    }
                    bottomBar
                }
            }
        }
        .sheet(isPresented: $showInfoSheet) {
            if let item = currentItem {
                MediaInfoSheet(item: item)
                    .presentationDetents([.medium])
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
                    .background(Color.black.opacity(0.45))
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
                    .background(Color.black.opacity(0.45))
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

private struct MediaPageView: View {
    @EnvironmentObject var vault: VaultStore
    let item: VaultItem

    @State private var image: UIImage? = nil
    @State private var scale: CGFloat = 1.0
    @State private var player: AVPlayer? = nil
    @State private var tempVideoURL: URL? = nil

    var body: some View {
        Group {
            if item.mediaType == .photo {
                if let uiImage = image {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    scale = min(max(1.0, value), 4.0)
                                }
                                .onEnded { _ in
                                    if scale < 1.15 {
                                        withAnimation { scale = 1.0 }
                                    }
                                }
                        )
                        .onTapGesture(count: 2) {
                            withAnimation {
                                scale = scale > 1.0 ? 1.0 : 2.5
                            }
                        }
                } else {
                    ProgressView().tint(.white)
                }
            } else {
                if let player = player {
                    VideoPlayer(player: player)
                } else {
                    ProgressView().tint(.white)
                }
            }
        }
        .onAppear {
            if item.mediaType == .photo {
                image = vault.decryptedImage(for: item)
            } else if let url = vault.temporaryVideoURL(for: item) {
                tempVideoURL = url
                player = AVPlayer(url: url)
            }
        }
        .onDisappear {
            player?.pause()
            player = nil
            vault.wipeTemporaryVideo(at: tempVideoURL)
            tempVideoURL = nil
            image = nil
        }
    }
}

private struct MediaInfoSheet: View {
    let item: VaultItem

    var body: some View {
        NavigationStack {
            List {
                LabeledContent("Filename", value: item.originalFilename)
                LabeledContent("Type", value: item.mediaType.rawValue.capitalized)
                LabeledContent("Dimensions", value: "\(item.width) × \(item.height)")
                LabeledContent("Encrypted Size", value: ByteCountFormatter.string(fromByteCount: item.byteSize, countStyle: .file))
                LabeledContent("Imported", value: item.importedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("SHA-256", value: String(item.sha256.prefix(16)) + "…")
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
