import SwiftUI
import PhotosUI
import Photos

enum LibraryGranularity: String, CaseIterable, Identifiable {
    case years = "Years"
    case months = "Months"
    case days = "Days"
    case all = "All Photos"

    var id: String { rawValue }
}

enum LibraryMediaFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case photos = "Photos"
    case videos = "Videos"
    case favorites = "Favorites"

    var id: String { rawValue }
}

/// GeometryReader-free 120fps grid cell with async off-main-thread thumbnail decryption + cancellation.
struct VaultGridCell: View {
    @EnvironmentObject var vault: VaultStore
    let item: VaultItem
    let isSelecting: Bool
    let isSelected: Bool
    var isBlurred: Bool = false
    let onTap: () -> Void

    @State private var thumb: UIImage? = nil

    var body: some View {
        Rectangle()
            .fill(Color(.secondarySystemBackground))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let img = thumb ?? vault.cachedThumbnail(for: item.id) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: isBlurred ? 16 : 0)
                } else {
                    Image(systemName: item.mediaType == .video ? "video.fill" : "photo")
                        .foregroundColor(.secondary.opacity(0.45))
                }
            }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if item.mediaType == .video {
                    HStack(spacing: 3) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9))
                        if let dur = item.duration {
                            Text(formatDuration(dur))
                                .font(.caption2.monospacedDigit().weight(.semibold))
                        }
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.55))
                    .clipShape(Capsule())
                    .padding(4)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if item.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.caption2)
                        .foregroundColor(.white)
                        .shadow(radius: 2)
                        .padding(5)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundColor(isSelected ? .blue : .white)
                        .background(Circle().fill(isSelected ? Color.white : Color.black.opacity(0.3)))
                        .padding(6)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .task(id: item.id) {
                if let cached = vault.cachedThumbnail(for: item.id) {
                    thumb = cached
                } else {
                    thumb = await vault.loadThumbnailAsync(for: item)
                }
            }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct VaultLibraryView: View {
    @EnvironmentObject var vault: VaultStore
    @ObservedObject private var theme = LiquidThemeManager.shared

    var title: String = "Library"
    var filterItems: [VaultItem]? = nil
    var targetAlbumId: UUID? = nil
    var embedInNavigationStack: Bool = true

    @State private var granularity: LibraryGranularity = .all
    @State private var mediaFilter: LibraryMediaFilter = .all
    @State private var sortOrder: VaultSortOrder = .newest
    @State private var searchQuery: String = ""

    @State private var isSelecting: Bool = false
    @State private var isPrivacyBlurred: Bool = false
    @State private var comparePair: [VaultItem]? = nil
    @State private var selectedIds: Set<UUID> = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPhotosPicker: Bool = false
    @State private var showPrivateCamera: Bool = false
    @State private var showAlbumPickerSheet: Bool = false
    @State private var viewerSelection: VaultItem? = nil
    @State private var slideshowItems: [VaultItem]? = nil
    @State private var pendingDeleteOriginals: [String] = []
    @State private var showDeleteOriginalsAlert: Bool = false
    @State private var bannerMessage: String? = nil

    private var displayedItems: [VaultItem] {
        var list = filterItems ?? vault.activeItems

        switch mediaFilter {
        case .all: break
        case .photos: list = list.filter { $0.mediaType == .photo }
        case .videos: list = list.filter { $0.mediaType == .video }
        case .favorites: list = list.filter { $0.isFavorite }
        }

        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            list = list.filter {
                $0.originalFilename.localizedCaseInsensitiveContains(q)
                    || $0.caption.localizedCaseInsensitiveContains(q)
                    || $0.tags.contains(where: { $0.localizedCaseInsensitiveContains(q) })
                    || $0.createdAt.formatted(date: .abbreviated, time: .omitted).localizedCaseInsensitiveContains(q)
            }
        }

        switch sortOrder {
        case .newest: list.sort { $0.createdAt > $1.createdAt }
        case .oldest: list.sort { $0.createdAt < $1.createdAt }
        case .largest: list.sort { $0.byteSize > $1.byteSize }
        }

        return list
    }

    private var columns: [GridItem] {
        let count: Int
        switch granularity {
        case .years: count = 2
        case .months: count = 3
        case .days: count = 3
        case .all: count = 4
        }
        return Array(repeating: GridItem(.flexible(), spacing: 2), count: count)
    }

    var body: some View {
        Group {
            if embedInNavigationStack {
                NavigationStack {
                    mainContent
                }
            } else {
                mainContent
            }
        }
    }

    private var mainContent: some View {
        ZStack(alignment: .bottom) {
            LiquidBackground()

            if displayedItems.isEmpty && searchQuery.isEmpty && mediaFilter == .all {
                emptyStateView
            } else {
                ScrollView {
                    if let progress = vault.importProgressText {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(progress)
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                        .padding(.top, 8)
                    } else if let banner = bannerMessage {
                        Text(banner)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.blue.opacity(0.14))
                            .clipShape(Capsule())
                            .padding(.top, 8)
                    }

                    // Filter Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(LibraryMediaFilter.allCases) { f in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        mediaFilter = f
                                    }
                                } label: {
                                    Text(f.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 7)
                                        .background {
                                            if mediaFilter == f {
                                                Capsule()
                                                    .fill(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .leading, endPoint: .trailing))
                                            } else {
                                                Capsule().fill(.ultraThinMaterial)
                                            }
                                        }
                                        .foregroundColor(mediaFilter == f ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }

                    if displayedItems.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.title)
                                .foregroundColor(.secondary)
                            Text("No Matching Items")
                                .font(.headline)
                        }
                        .padding(.top, 60)
                    } else if granularity == .all {
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(displayedItems) { item in
                                VaultGridCell(
                                    item: item,
                                    isSelecting: isSelecting,
                                    isSelected: selectedIds.contains(item.id),
                                    isBlurred: isPrivacyBlurred,
                                    onTap: { handleCellTap(item) }
                                )
                            }
                        }
                    } else {
                        groupedSectionsView
                    }

                    Spacer().frame(height: 150)
                }
            }

            bottomFloatingControls
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $searchQuery, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search caption, #tag, filename, date")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !displayedItems.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isPrivacyBlurred.toggle()
                        }
                    } label: {
                        Image(systemName: isPrivacyBlurred ? "eye.slash.fill" : "eye")
                    }

                    Button(isSelecting ? "Done" : "Select") {
                        withAnimation {
                            isSelecting.toggle()
                            if !isSelecting { selectedIds.removeAll() }
                        }
                    }
                }

                if !isSelecting {
                    Menu {
                        Picker("Sort Order", selection: $sortOrder) {
                            ForEach(VaultSortOrder.allCases) { order in
                                Text(order.rawValue).tag(order)
                            }
                        }
                        Divider()
                        Button {
                            showPhotosPicker = true
                        } label: {
                            Label("Import from Photos", systemImage: "photo.on.rectangle.angled")
                        }
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button {
                                showPrivateCamera = true
                            } label: {
                                Label("Private Camera", systemImage: "camera")
                            }
                        }
                        if !displayedItems.isEmpty {
                            Divider()
                            Button {
                                startSlideshow(with: displayedItems)
                            } label: {
                                Label("Play Slideshow", systemImage: "play.rectangle")
                            }
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }

                    Button {
                        vault.lock()
                    } label: {
                        Image(systemName: "lock.fill")
                    }
                }
            }
        }
        .photosPicker(
            isPresented: $showPhotosPicker,
            selection: $pickerItems,
            maxSelectionCount: 50,
            matching: .any(of: [.images, .videos]),
            photoLibrary: .shared()
        )
        .onChange(of: pickerItems) { newItems in
            guard !newItems.isEmpty else { return }
            Task {
                await handleImport(items: newItems)
            }
        }
        .fullScreenCover(isPresented: $showPrivateCamera) {
            PrivateCameraView { image in
                Task {
                    if let data = image.jpegData(compressionQuality: 0.90) {
                        _ = try? await vault.importImageDataAsync(
                            data,
                            filename: "CAM_\(Int(Date().timeIntervalSince1970)).jpg",
                            albumId: targetAlbumId
                        )
                    }
                }
            }
        }
        .fullScreenCover(item: $viewerSelection) { item in
            VaultMediaViewerView(
                items: displayedItems,
                initialItem: item,
                onStartSlideshow: {
                    viewerSelection = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        startSlideshow(with: displayedItems)
                    }
                }
            )
            .environmentObject(vault)
        }
        .fullScreenCover(isPresented: Binding(
            get: { slideshowItems != nil },
            set: { if !$0 { slideshowItems = nil } }
        )) {
            if let items = slideshowItems {
                VaultSlideshowView(items: items)
                    .environmentObject(vault)
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { comparePair != nil },
            set: { if !$0 { comparePair = nil } }
        )) {
            if let pair = comparePair, pair.count == 2 {
                PhotoCompareSheet(leftItem: pair[0], rightItem: pair[1])
                    .environmentObject(vault)
            }
        }
        .sheet(isPresented: $showAlbumPickerSheet) {
            AddToAlbumSheet(itemIds: selectedIds) {
                isSelecting = false
                selectedIds.removeAll()
            }
            .environmentObject(vault)
        }
        .alert("Delete Originals from Photos?", isPresented: $showDeleteOriginalsAlert) {
            Button("Keep Originals", role: .cancel) {
                pendingDeleteOriginals.removeAll()
            }
            Button("Delete Originals", role: .destructive) {
                let ids = pendingDeleteOriginals
                pendingDeleteOriginals.removeAll()
                Task {
                    await vault.deleteOriginalsFromSystemPhotos(localIdentifiers: ids)
                }
            }
        } message: {
            Text("Items have been encrypted inside your private library. Remove the original copies from iPhone Photos?")
        }
    }

    private func handleCellTap(_ item: VaultItem) {
        if isSelecting {
            if selectedIds.contains(item.id) {
                selectedIds.remove(item.id)
            } else {
                selectedIds.insert(item.id)
            }
        } else {
            viewerSelection = item
        }
    }

    // MARK: - Grouped Timeline View

    private var groupedSectionsView: some View {
        let groups = groupItems(displayedItems, by: granularity)
        return LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.title)
                        .font(.headline)
                        .padding(.horizontal, 12)
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(group.items) { item in
                            VaultGridCell(
                                item: item,
                                isSelecting: isSelecting,
                                isSelected: selectedIds.contains(item.id),
                                isBlurred: isPrivacyBlurred,
                                onTap: { handleCellTap(item) }
                            )
                        }
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private func groupItems(_ items: [VaultItem], by mode: LibraryGranularity) -> [(title: String, items: [VaultItem])] {
        let formatter = DateFormatter()
        switch mode {
        case .years: formatter.dateFormat = "yyyy"
        case .months: formatter.dateFormat = "MMMM yyyy"
        case .days: formatter.dateStyle = .medium
        case .all: formatter.dateStyle = .short
        }

        var order: [String] = []
        var dict: [String: [VaultItem]] = [:]
        for item in items {
            let key = formatter.string(from: item.createdAt)
            if dict[key] == nil { order.append(key) }
            dict[key, default: []].append(item)
        }
        return order.map { ($0, dict[$0] ?? []) }
    }

    // MARK: - Bottom Bar

    @ViewBuilder
    private var bottomFloatingControls: some View {
        if isSelecting {
            HStack(spacing: 18) {
                if selectedIds.count == 2 {
                    let chosenPhotos = displayedItems.filter { selectedIds.contains($0.id) && $0.mediaType == .photo }
                    if chosenPhotos.count == 2 {
                        Button {
                            comparePair = chosenPhotos
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "rectangle.split.2x1")
                                Text("Compare").font(.caption2)
                            }
                        }
                    }
                }

                Button {
                    let chosen = displayedItems.filter { selectedIds.contains($0.id) }
                    startSlideshow(with: chosen)
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "play.rectangle")
                        Text("Slideshow").font(.caption2)
                    }
                }
                .disabled(selectedIds.isEmpty)

                Button {
                    showAlbumPickerSheet = true
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "folder.badge.plus")
                        Text("Album").font(.caption2)
                    }
                }
                .disabled(selectedIds.isEmpty)

                Button {
                    let chosen = displayedItems.filter { selectedIds.contains($0.id) }
                    Task {
                        let count = await vault.exportToSystemPhotos(chosen)
                        bannerMessage = "Exported \(count) item(s) to Photos"
                        isSelecting = false
                        selectedIds.removeAll()
                    }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "square.and.arrow.up")
                        Text("Unhide").font(.caption2)
                    }
                }
                .disabled(selectedIds.isEmpty)

                Button(role: .destructive) {
                    vault.softDelete(selectedIds)
                    selectedIds.removeAll()
                    isSelecting = false
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "trash")
                        Text("Delete").font(.caption2)
                    }
                }
                .disabled(selectedIds.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .padding(.bottom, embedInNavigationStack ? 82 : 16)
        } else if !displayedItems.isEmpty {
            HStack(spacing: 4) {
                ForEach(LibraryGranularity.allCases) { mode in
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            granularity = mode
                        }
                    } label: {
                        Text(mode.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background {
                                if granularity == mode {
                                    Capsule()
                                        .fill(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .leading, endPoint: .trailing))
                                }
                            }
                            .foregroundColor(granularity == mode ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
            .padding(.bottom, embedInNavigationStack ? 82 : 16)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 52))
                .foregroundStyle(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
            Text("No Photos or Videos")
                .font(.title3.weight(.semibold))
            Text("Tap + to import from iPhone Photos or capture directly with the Private Camera.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Button {
                showPhotosPicker = true
            } label: {
                Label("Import Media", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .background(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .leading, endPoint: .trailing))
                    .clipShape(Capsule())
            }
            .padding(.top, 4)
        }
        .padding(28)
        .liquidGlassCard(cornerRadius: 24)
        .padding(.horizontal, 24)
        .padding(.bottom, 90)
    }

    // MARK: - Helpers

    private func startSlideshow(with items: [VaultItem]) {
        let photoItems = items.filter { $0.mediaType == .photo }
        guard !photoItems.isEmpty else {
            bannerMessage = "Slideshow requires at least 1 photo."
            return
        }
        slideshowItems = photoItems
    }

    private func handleImport(items: [PhotosPickerItem]) async {
        var imported = 0
        var skipped = 0
        var assetIds: [String] = []
        let total = items.count

        for (index, item) in items.enumerated() {
            vault.importProgressText = "Encrypting \(index + 1) of \(total)…"
            if let identifier = item.itemIdentifier {
                assetIds.append(identifier)
            }
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    if (try? await vault.importVideoDataAsync(data, filename: "VID_\(Int(Date().timeIntervalSince1970))_\(index).mov", albumId: targetAlbumId)) == true {
                        imported += 1
                    } else {
                        skipped += 1
                    }
                }
            } else {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    if (try? await vault.importImageDataAsync(data, filename: "IMG_\(Int(Date().timeIntervalSince1970))_\(index).jpg", albumId: targetAlbumId)) == true {
                        imported += 1
                    } else {
                        skipped += 1
                    }
                }
            }
        }

        vault.importProgressText = nil
        pickerItems.removeAll()
        bannerMessage = skipped > 0
            ? "Imported \(imported), skipped \(skipped) duplicate(s)"
            : "Encrypted & imported \(imported) item(s)"

        if imported > 0 && !assetIds.isEmpty {
            pendingDeleteOriginals = assetIds
            showDeleteOriginalsAlert = true
        }
    }
}

// MARK: - Side-by-Side Photo Compare

struct PhotoCompareSheet: View {
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) private var dismiss

    let leftItem: VaultItem
    let rightItem: VaultItem

    @State private var leftImg: UIImage? = nil
    @State private var rightImg: UIImage? = nil

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let isLandscape = geo.size.width > geo.size.height
                Group {
                    if isLandscape {
                        HStack(spacing: 4) {
                            comparePane(img: leftImg, item: leftItem)
                            comparePane(img: rightImg, item: rightItem)
                        }
                    } else {
                        VStack(spacing: 4) {
                            comparePane(img: leftImg, item: leftItem)
                            comparePane(img: rightImg, item: rightItem)
                        }
                    }
                }
                .background(Color.black)
            }
            .navigationTitle("Compare Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                leftImg = await vault.loadFullImageAsync(for: leftItem)
                rightImg = await vault.loadFullImageAsync(for: rightItem)
            }
        }
    }

    private func comparePane(img: UIImage?, item: VaultItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color.black
            if let ui = img {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text("\(item.originalFilename) • \(item.width)×\(item.height)")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.6))
                .clipShape(Capsule())
                .padding(8)
        }
    }
}

// MARK: - Private Camera

struct PrivateCameraView: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: PrivateCameraView
        init(_ parent: PrivateCameraView) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCapture(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Add to Album Sheet

struct AddToAlbumSheet: View {
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) private var dismiss

    let itemIds: Set<UUID>
    let onComplete: () -> Void
    @State private var newAlbumName: String = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Create New Album") {
                    HStack {
                        TextField("Album Name", text: $newAlbumName)
                        Button("Add") {
                            let name = newAlbumName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !name.isEmpty else { return }
                            vault.createAlbum(name: name)
                            if let album = vault.manifest.albums.last {
                                vault.addItems(itemIds, to: album)
                            }
                            onComplete()
                            dismiss()
                        }
                        .disabled(newAlbumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if !vault.manifest.albums.isEmpty {
                    Section("Existing Albums") {
                        ForEach(vault.manifest.albums) { album in
                            Button(album.name) {
                                vault.addItems(itemIds, to: album)
                                onComplete()
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add to Album")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
