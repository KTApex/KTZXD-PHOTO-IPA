import SwiftUI

private struct LiquidAlbumCoverCard: View {
    @EnvironmentObject var vault: VaultStore
    let title: String
    let count: Int
    let coverItem: VaultItem?
    let fallbackSymbol: String
    let tintColor: Color
    let isLocked: Bool

    @State private var thumb: UIImage? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(tintColor.opacity(0.16))
                .aspectRatio(1.15, contentMode: .fit)
                .overlay {
                    if !isLocked, let item = coverItem, let img = thumb ?? vault.cachedThumbnail(for: item.id) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: isLocked ? "lock.shield.fill" : fallbackSymbol)
                            .font(.system(size: 34, weight: .medium))
                            .foregroundColor(isLocked ? .orange : tintColor)
                    }
                }
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if isLocked {
                        Image(systemName: "lock.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white)
                            .padding(6)
                            .background(Color.orange.opacity(0.9))
                            .clipShape(Circle())
                            .padding(8)
                    }
                }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(isLocked ? "Locked" : "\(count) item\(count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .liquidGlassCard(cornerRadius: 20)
        .task(id: coverItem?.id) {
            guard !isLocked, let item = coverItem else { return }
            if let cached = vault.cachedThumbnail(for: item.id) {
                thumb = cached
            } else {
                thumb = await vault.loadThumbnailAsync(for: item)
            }
        }
    }
}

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

    private let gridColumns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                LiquidBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        // My Albums (2-column Liquid Glass Cover Cards)
                        VStack(alignment: .leading, spacing: 12) {
                            Text("My Albums")
                                .font(.headline)
                                .padding(.horizontal, 4)

                            LazyVGrid(columns: gridColumns, spacing: 14) {
                                NavigationLink {
                                    VaultLibraryView(title: "Recents", filterItems: vault.activeItems, embedInNavigationStack: false)
                                } label: {
                                    LiquidAlbumCoverCard(
                                        title: "Recents",
                                        count: vault.activeItems.count,
                                        coverItem: vault.activeItems.first,
                                        fallbackSymbol: "clock.fill",
                                        tintColor: .blue,
                                        isLocked: false
                                    )
                                }
                                .buttonStyle(.plain)

                                NavigationLink {
                                    VaultLibraryView(title: "Favorites", filterItems: vault.favoriteItems, embedInNavigationStack: false)
                                } label: {
                                    LiquidAlbumCoverCard(
                                        title: "Favorites",
                                        count: vault.favoriteItems.count,
                                        coverItem: vault.favoriteItems.first,
                                        fallbackSymbol: "heart.fill",
                                        tintColor: .pink,
                                        isLocked: false
                                    )
                                }
                                .buttonStyle(.plain)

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
                                                LiquidAlbumCoverCard(
                                                    title: album.name,
                                                    count: albumItems.count,
                                                    coverItem: nil,
                                                    fallbackSymbol: "folder.fill",
                                                    tintColor: .indigo,
                                                    isLocked: true
                                                )
                                            }
                                            .buttonStyle(.plain)
                                        } else {
                                            NavigationLink {
                                                VaultLibraryView(title: album.name, filterItems: albumItems, targetAlbumId: album.id, embedInNavigationStack: false)
                                            } label: {
                                                LiquidAlbumCoverCard(
                                                    title: album.name,
                                                    count: albumItems.count,
                                                    coverItem: albumItems.first,
                                                    fallbackSymbol: "folder.fill",
                                                    tintColor: .indigo,
                                                    isLocked: false
                                                )
                                            }
                                            .buttonStyle(.plain)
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
                            }
                        }

                        // Media Types & Utilities Glass Card
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Media Types & Utilities")
                                .font(.headline)
                                .padding(.horizontal, 4)

                            let photos = vault.activeItems.filter { $0.mediaType == .photo }
                            let videos = vault.activeItems.filter { $0.mediaType == .video }

                            VStack(spacing: 0) {
                                NavigationLink {
                                    VaultLibraryView(title: "Photos", filterItems: photos, embedInNavigationStack: false)
                                } label: {
                                    glassUtilityRow(title: "Photos", count: photos.count, symbol: "photo.fill", color: .teal)
                                }
                                .buttonStyle(.plain)

                                Divider().padding(.leading, 48)

                                NavigationLink {
                                    VaultLibraryView(title: "Videos", filterItems: videos, embedInNavigationStack: false)
                                } label: {
                                    glassUtilityRow(title: "Videos", count: videos.count, symbol: "video.fill", color: .purple)
                                }
                                .buttonStyle(.plain)

                                Divider().padding(.leading, 48)

                                NavigationLink {
                                    RecentlyDeletedView()
                                        .environmentObject(vault)
                                } label: {
                                    glassUtilityRow(title: "Recently Deleted", count: vault.deletedItems.count, symbol: "trash.fill", color: .red)
                                }
                                .buttonStyle(.plain)
                            }
                            .liquidGlassCard(cornerRadius: 20)
                        }

                        Spacer().frame(height: 96)
                    }
                    .padding()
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
                        Image(systemName: "plus.circle.fill")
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
                Text("Long-press any album card to lock or unlock it individually.")
            }
        }
    }

    private func glassUtilityRow(title: String, count: Int, symbol: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundColor(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(title)
                .font(.body.weight(.medium))
                .foregroundColor(.primary)
            Spacer()
            Text("\(count)")
                .font(.subheadline)
                .foregroundColor(.secondary)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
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
        ZStack {
            LiquidBackground()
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
                .padding(24)
                .liquidGlassCard(cornerRadius: 22)
                .padding()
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
                    Spacer().frame(height: 100)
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
