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

struct VaultLibraryView: View {
    @EnvironmentObject var vault: VaultStore

    var title: String = "Library"
    var filterItems: [VaultItem]? = nil
    var targetAlbumId: UUID? = nil
    var embedInNavigationStack: Bool = true

    @State private var granularity: LibraryGranularity = .all
    @State private var isSelecting: Bool = false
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
        filterItems ?? vault.activeItems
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
                if displayedItems.isEmpty {
                    emptyStateView
                } else {
                    ScrollView {
                        if let banner = bannerMessage {
                            Text(banner)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.blue.opacity(0.14))
                                .clipShape(Capsule())
                                .padding(.top, 8)
                        }

                        if granularity == .all {
                            LazyVGrid(columns: columns, spacing: 2) {
                                ForEach(displayedItems) { item in
                                    gridCell(for: item)
                                }
                            }
                        } else {
                            groupedSectionsView
                        }
                        Spacer().frame(height: 84)
                    }
                }

                bottomFloatingControls
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !displayedItems.isEmpty {
                        Button(isSelecting ? "Done" : "Select") {
                            withAnimation {
                                isSelecting.toggle()
                                if !isSelecting { selectedIds.removeAll() }
                            }
                        }
                    }

                    if !isSelecting {
                        Menu {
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
                    if let data = image.jpegData(compressionQuality: 0.92) {
                        _ = try? vault.importImageData(
                            data,
                            filename: "CAM_\(Int(Date().timeIntervalSince1970)).jpg",
                            albumId: targetAlbumId
                        )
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
                            gridCell(for: item)
                        }
                    }
                }
            }
        }
        .padding(.top, 8)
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

    // MARK: - Grid Cell

    private func gridCell(for item: VaultItem) -> some View {
        let isSelected = selectedIds.contains(item.id)
        return GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                if let thumb = vault.thumbnail(for: item) {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.width)
                        .clipped()
                } else {
                    Color(.secondarySystemBackground)
                        .overlay(
                            Image(systemName: item.mediaType == .video ? "video.fill" : "photo")
                                .foregroundColor(.secondary)
                        )
                }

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

                if item.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.caption2)
                        .foregroundColor(.white)
                        .shadow(radius: 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(5)
                }

                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundColor(isSelected ? .blue : .white)
                        .background(Circle().fill(isSelected ? Color.white : Color.black.opacity(0.3)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(6)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if isSelecting {
                    if isSelected {
                        selectedIds.remove(item.id)
                    } else {
                        selectedIds.insert(item.id)
                    }
                } else {
                    viewerSelection = item
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    // MARK: - Bottom Bar (iPhone Photos Granularity Pill / Batch Actions)

    @ViewBuilder
    private var bottomFloatingControls: some View {
        if isSelecting {
            HStack(spacing: 22) {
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
            .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            .padding(.bottom, 12)
        } else if !displayedItems.isEmpty {
            HStack(spacing: 4) {
                ForEach(LibraryGranularity.allCases) { mode in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            granularity = mode
                        }
                    } label: {
                        Text(mode.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(granularity == mode ? Color.primary.opacity(0.15) : Color.clear)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .padding(.bottom, 12)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 52))
                .foregroundColor(.secondary)
            Text("No Photos or Videos")
                .font(.title3.weight(.semibold))
            Text("Tap + to import from iPhone Photos or capture directly with the Private Camera.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            Button {
                showPhotosPicker = true
            } label: {
                Label("Import Media", systemImage: "plus")
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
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

        for item in items {
            if let identifier = item.itemIdentifier {
                assetIds.append(identifier)
            }
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    if (try? vault.importVideoData(data, filename: "VID_\(Int(Date().timeIntervalSince1970)).mov", albumId: targetAlbumId)) == true {
                        imported += 1
                    } else {
                        skipped += 1
                    }
                }
            } else {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    if (try? vault.importImageData(data, filename: "IMG_\(Int(Date().timeIntervalSince1970)).jpg", albumId: targetAlbumId)) == true {
                        imported += 1
                    } else {
                        skipped += 1
                    }
                }
            }
        }

        pickerItems.removeAll()
        bannerMessage = skipped > 0
            ? "Imported \(imported), skipped \(skipped) duplicate(s)"
            : "Encrypted & imported \(imported) item(s)"

        if imported > 0 && !assetIds.isEmpty {
            pendingDeleteOriginals = assetIds
            showDeleteOriginalsAlert = true
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Private Camera (Never touches System Photos)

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
