import SwiftUI

struct VaultAlbumsView: View {
    @EnvironmentObject var vault: VaultStore

    @State private var showCreateAlbumAlert: Bool = false
    @State private var newAlbumName: String = ""

    @State private var unlockedAlbumIds: Set<UUID> = []
    @State private var albumToUnlock: VaultAlbum? = nil
    @State private var albumUnlockPinInput: String = ""
    @State private var albumUnlockError: Bool = false
    @State private var openedLockedAlbum: VaultAlbum? = nil

    @State private var albumToSetLock: VaultAlbum? = nil
    @State private var newAlbumLockPin: String = ""

    var body: some View {
        NavigationStack {
            List {
                Section("My Albums") {
                    NavigationLink {
                        VaultLibraryView(title: "Recents", filterItems: vault.activeItems, embedInNavigationStack: false)
                    } label: {
                        albumRow(title: "Recents", count: vault.activeItems.count, symbol: "clock.fill", color: .blue, locked: false)
                    }

                    NavigationLink {
                        VaultLibraryView(title: "Favorites", filterItems: vault.favoriteItems, embedInNavigationStack: false)
                    } label: {
                        albumRow(title: "Favorites", count: vault.favoriteItems.count, symbol: "heart.fill", color: .pink, locked: false)
                    }

                    ForEach(vault.manifest.albums) { album in
                        let albumItems = vault.items(in: album)
                        let needsPin = album.isLocked && !unlockedAlbumIds.contains(album.id)

                        Group {
                            if needsPin {
                                Button {
                                    albumUnlockPinInput = ""
                                    albumUnlockError = false
                                    albumToUnlock = album
                                } label: {
                                    albumRow(title: album.name, count: albumItems.count, symbol: "folder.fill", color: .indigo, locked: true)
                                }
                                .buttonStyle(.plain)
                            } else {
                                NavigationLink {
                                    VaultLibraryView(title: album.name, filterItems: albumItems, targetAlbumId: album.id, embedInNavigationStack: false)
                                } label: {
                                    albumRow(title: album.name, count: albumItems.count, symbol: "folder.fill", color: .indigo, locked: album.isLocked)
                                }
                            }
                        }
                        .contextMenu {
                            if album.isLocked {
                                Button {
                                    vault.removeAlbumLock(album)
                                    unlockedAlbumIds.remove(album.id)
                                } label: {
                                    Label("Remove Album Lock", systemImage: "lock.open")
                                }
                            } else {
                                Button {
                                    newAlbumLockPin = ""
                                    albumToSetLock = album
                                } label: {
                                    Label("Lock Album with PIN", systemImage: "lock")
                                }
                            }
                            Button(role: .destructive) {
                                vault.deleteAlbum(album)
                            } label: {
                                Label("Delete Album", systemImage: "trash")
                            }
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            vault.deleteAlbum(vault.manifest.albums[idx])
                        }
                    }
                }

                Section("Media Types") {
                    let photos = vault.activeItems.filter { $0.mediaType == .photo }
                    let videos = vault.activeItems.filter { $0.mediaType == .video }

                    NavigationLink {
                        VaultLibraryView(title: "Photos", filterItems: photos, embedInNavigationStack: false)
                    } label: {
                        albumRow(title: "Photos", count: photos.count, symbol: "photo", color: .teal, locked: false)
                    }

                    NavigationLink {
                        VaultLibraryView(title: "Videos", filterItems: videos, embedInNavigationStack: false)
                    } label: {
                        albumRow(title: "Videos", count: videos.count, symbol: "video", color: .purple, locked: false)
                    }
                }

                Section("Utilities") {
                    NavigationLink {
                        RecentlyDeletedView()
                            .environmentObject(vault)
                    } label: {
                        albumRow(title: "Recently Deleted", count: vault.deletedItems.count, symbol: "trash", color: .red, locked: false)
                    }
                }
            }
            .navigationTitle("Albums")
            .navigationDestination(isPresented: Binding(
                get: { openedLockedAlbum != nil },
                set: { if !$0 { openedLockedAlbum = nil } }
            )) {
                if let album = openedLockedAlbum {
                    VaultLibraryView(
                        title: album.name,
                        filterItems: vault.items(in: album),
                        targetAlbumId: album.id,
                        embedInNavigationStack: false
                    )
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showCreateAlbumAlert = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    Button {
                        vault.lock()
                    } label: {
                        Image(systemName: "lock.fill")
                    }
                }
            }
            .alert("New Album", isPresented: $showCreateAlbumAlert) {
                TextField("Album Name", text: $newAlbumName)
                Button("Cancel", role: .cancel) { newAlbumName = "" }
                Button("Create") {
                    vault.createAlbum(name: newAlbumName)
                    newAlbumName = ""
                }
            }
            .alert("Unlock Album", isPresented: Binding(
                get: { albumToUnlock != nil },
                set: { if !$0 { albumToUnlock = nil } }
            )) {
                SecureField("Album PIN", text: $albumUnlockPinInput)
                    .keyboardType(.numberPad)
                Button("Cancel", role: .cancel) { albumToUnlock = nil }
                Button("Unlock") {
                    if let target = albumToUnlock {
                        if vault.verifyAlbumPin(target, pin: albumUnlockPinInput) {
                            unlockedAlbumIds.insert(target.id)
                            openedLockedAlbum = target
                            albumToUnlock = nil
                        } else {
                            albumUnlockError = true
                            UINotificationFeedbackGenerator().notificationOccurred(.error)
                        }
                    }
                }
            } message: {
                Text(albumUnlockError ? "Incorrect Album PIN. Try again." : "Enter the PIN for this locked album.")
            }
            .alert("Lock Album with PIN", isPresented: Binding(
                get: { albumToSetLock != nil },
                set: { if !$0 { albumToSetLock = nil } }
            )) {
                SecureField("4–6 digit PIN", text: $newAlbumLockPin)
                    .keyboardType(.numberPad)
                Button("Cancel", role: .cancel) { albumToSetLock = nil }
                Button("Lock") {
                    if let target = albumToSetLock, newAlbumLockPin.count >= 4 {
                        try? vault.setAlbumLock(target, pin: newAlbumLockPin)
                        unlockedAlbumIds.remove(target.id)
                    }
                    albumToSetLock = nil
                }
            } message: {
                Text("Long-press any album to lock or unlock it individually.")
            }
        }
    }

    private func albumRow(title: String, count: Int, symbol: String, color: Color, locked: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundColor(color)
                .frame(width: 26)
            Text(title)
            if locked {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundColor(.orange)
            }
            Spacer()
            Text(locked ? "•••" : "\(count)")
                .foregroundColor(.secondary)
        }
    }
}

private struct TrashGridCell: View {
    @EnvironmentObject var vault: VaultStore
    let item: VaultItem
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
                }
            }
            .clipped()
            .overlay(alignment: .bottom) {
                Text("\(item.daysUntilPermanentDelete)d left")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.6))
                    .clipShape(Capsule())
                    .padding(4)
            }
            .task(id: item.id) {
                if let cached = vault.cachedThumbnail(for: item.id) {
                    thumb = cached
                } else {
                    thumb = await vault.loadThumbnailAsync(for: item)
                }
            }
    }
}

struct RecentlyDeletedView: View {
    @EnvironmentObject var vault: VaultStore
    @State private var showEmptyConfirm: Bool = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        Group {
            if vault.deletedItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "trash")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("Recently Deleted is Empty")
                        .font(.headline)
                    Text("Deleted items remain here for 30 days before permanent removal.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(vault.deletedItems) { item in
                            TrashGridCell(item: item)
                                .contextMenu {
                                    Button {
                                        vault.restoreFromTrash([item.id])
                                    } label: {
                                        Label("Recover", systemImage: "arrow.uturn.backward")
                                    }
                                    Button(role: .destructive) {
                                        vault.permanentlyDelete([item.id])
                                    } label: {
                                        Label("Delete Permanently", systemImage: "trash")
                                    }
                                }
                        }
                    }
                }
            }
        }
        .navigationTitle("Recently Deleted")
        .toolbar {
            if !vault.deletedItems.isEmpty {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Recover All") {
                        vault.restoreFromTrash(Set(vault.deletedItems.map { $0.id }))
                    }
                    Button("Empty", role: .destructive) {
                        showEmptyConfirm = true
                    }
                }
            }
        }
        .alert("Empty Recently Deleted?", isPresented: $showEmptyConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Delete All Permanently", role: .destructive) {
                vault.emptyTrash()
            }
        } message: {
            Text("This action permanently destroys encrypted files and cannot be undone.")
        }
    }
}
