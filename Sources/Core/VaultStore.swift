import Foundation
import SwiftUI
import CryptoKit
import LocalAuthentication
import UIKit
import AVFoundation
import Photos

@MainActor
final class VaultStore: ObservableObject {
    @Published var isUnlocked: Bool = false
    @Published var isConfigured: Bool = false
    @Published var manifest: VaultManifest = VaultManifest()
    @Published var failedAttempts: Int = 0
    @Published var lockoutUntil: Date? = nil
    @Published var isBusy: Bool = false
    @Published var statusMessage: String? = nil

    private var masterKey: SymmetricKey?
    private var thumbnailCache: [UUID: UIImage] = [:]

    private let fileManager = FileManager.default

    private var vaultDirectory: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("PocketBooksVault", isDirectory: true)
    }

    private var blobsDirectory: URL { vaultDirectory.appendingPathComponent("blobs", isDirectory: true) }
    private var thumbsDirectory: URL { vaultDirectory.appendingPathComponent("thumbs", isDirectory: true) }
    private var manifestURL: URL { vaultDirectory.appendingPathComponent("manifest.enc") }

    init() {
        ensureDirectories()
        isConfigured = KeychainService.load(for: .pinHash) != nil && KeychainService.load(for: .masterKey) != nil
    }

    private func ensureDirectories() {
        let dirs = [vaultDirectory, blobsDirectory, thumbsDirectory]
        for dir in dirs {
            if !fileManager.fileExists(atPath: dir.path) {
                try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            var mutableDir = dir
            try? mutableDir.setResourceValues(resourceValues)
        }
    }

    // MARK: - Auth & Setup

    var secretSearchCode: String {
        if let data = KeychainService.load(for: .secretSearchCode),
           let code = String(data: data, encoding: .utf8),
           !code.isEmpty {
            return code
        }
        return "#1234"
    }

    var isLockedOut: Bool {
        guard let until = lockoutUntil else { return false }
        return Date() < until
    }

    var remainingLockoutSeconds: Int {
        guard let until = lockoutUntil else { return 0 }
        return max(0, Int(until.timeIntervalSinceNow.rounded(.up)))
    }

    func setupVault(pin: String, secretCode: String, recoveryPhrase: String) throws {
        let newMasterKey = CryptoService.generateMasterKey()
        let keyData = newMasterKey.withUnsafeBytes { Data($0) }

        let pinSalt = CryptoService.randomBytes(count: 32)
        let pinHash = try CryptoService.hashSecret(pin, salt: pinSalt)

        let recSalt = CryptoService.randomBytes(count: 32)
        let recHash = try CryptoService.hashSecret(recoveryPhrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines), salt: recSalt)

        KeychainService.save(keyData, for: .masterKey)
        KeychainService.save(pinHash, for: .pinHash)
        KeychainService.save(pinSalt, for: .pinSalt)
        KeychainService.save(recHash, for: .recoveryHash)
        KeychainService.save(recSalt, for: .recoverySalt)
        KeychainService.save(Data(secretCode.utf8), for: .secretSearchCode)

        self.masterKey = newMasterKey
        self.manifest = VaultManifest()
        try saveManifest()

        self.isConfigured = true
        self.isUnlocked = true
        self.failedAttempts = 0
        self.lockoutUntil = nil
    }

    func verifyPinAndUnlock(_ pin: String) -> Bool {
        if isLockedOut { return false }

        guard let storedHash = KeychainService.load(for: .pinHash),
              let salt = KeychainService.load(for: .pinSalt),
              let computed = try? CryptoService.hashSecret(pin, salt: salt),
              computed == storedHash else {
            registerFailedAttempt(enteredCode: pin)
            return false
        }

        return completeUnlock()
    }

    func verifySearchCodeAndUnlock(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isConfigured, !trimmed.isEmpty, trimmed == secretSearchCode else {
            return false
        }
        if isLockedOut { return false }
        return completeUnlock()
    }

    func unlockWithBiometrics() async -> Bool {
        guard isConfigured, !isLockedOut else { return false }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return false
        }
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "Unlock Private Library"
            )
            if success {
                return completeUnlock()
            }
        } catch {
            return false
        }
        return false
    }

    func recoverVault(with phrase: String, newPin: String) -> Bool {
        let normalized = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard let storedHash = KeychainService.load(for: .recoveryHash),
              let salt = KeychainService.load(for: .recoverySalt),
              let computed = try? CryptoService.hashSecret(normalized, salt: salt),
              computed == storedHash else {
            return false
        }
        let newSalt = CryptoService.randomBytes(count: 32)
        guard let newHash = try? CryptoService.hashSecret(newPin, salt: newSalt) else {
            return false
        }
        KeychainService.save(newHash, for: .pinHash)
        KeychainService.save(newSalt, for: .pinSalt)
        failedAttempts = 0
        lockoutUntil = nil
        return completeUnlock()
    }

    private func completeUnlock() -> Bool {
        guard let keyData = KeychainService.load(for: .masterKey) else { return false }
        let key = SymmetricKey(data: keyData)
        self.masterKey = key
        loadManifest()
        purgeExpiredTrash()
        self.failedAttempts = 0
        self.lockoutUntil = nil
        self.isUnlocked = true
        return true
    }

    func lock() {
        isUnlocked = false
        masterKey = nil
        thumbnailCache.removeAll()
        manifest = VaultManifest()
    }

    func updatePin(to newPin: String) throws {
        let salt = CryptoService.randomBytes(count: 32)
        let hash = try CryptoService.hashSecret(newPin, salt: salt)
        KeychainService.save(hash, for: .pinHash)
        KeychainService.save(salt, for: .pinSalt)
    }

    func updateSecretSearchCode(to code: String) {
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        KeychainService.save(Data(cleaned.utf8), for: .secretSearchCode)
        objectWillChange.send()
    }

    private func registerFailedAttempt(enteredCode: String) {
        failedAttempts += 1

        // Record attempt if we can load manifest with stored key
        if let keyData = KeychainService.load(for: .masterKey) {
            let key = SymmetricKey(data: keyData)
            if let enc = try? Data(contentsOf: manifestURL),
               let plain = try? CryptoService.decrypt(enc, using: key) {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                if var loaded = try? decoder.decode(VaultManifest.self, from: plain) {
                    let masked = String(repeating: "•", count: min(enteredCode.count, 8))
                    loaded.breakInAttempts.insert(
                        BreakInAttempt(id: UUID(), timestamp: Date(), enteredCode: masked),
                        at: 0
                    )
                    if loaded.breakInAttempts.count > 50 {
                        loaded.breakInAttempts = Array(loaded.breakInAttempts.prefix(50))
                    }
                    if loaded.settings.selfDestructEnabled && failedAttempts >= loaded.settings.selfDestructLimit {
                        wipeVaultCompletely()
                        return
                    }
                    if loaded.settings.lockoutEnabled {
                        if failedAttempts >= 5 {
                            lockoutUntil = Date().addingTimeInterval(300)
                        } else if failedAttempts >= 3 {
                            lockoutUntil = Date().addingTimeInterval(30)
                        }
                    }
                    let encoder = JSONEncoder()
                    encoder.dateEncodingStrategy = .iso8601
                    if let updatedPlain = try? encoder.encode(loaded),
                       let updatedEnc = try? CryptoService.encrypt(updatedPlain, using: key) {
                        try? updatedEnc.write(to: manifestURL, options: .atomic)
                    }
                }
            }
        }
    }

    func wipeVaultCompletely() {
        lock()
        try? fileManager.removeItem(at: vaultDirectory)
        KeychainService.deleteAll()
        ensureDirectories()
        isConfigured = false
        failedAttempts = 0
        lockoutUntil = nil
    }

    // MARK: - Manifest Persistence

    private func loadManifest() {
        guard let key = masterKey else { return }
        guard fileManager.fileExists(atPath: manifestURL.path),
              let enc = try? Data(contentsOf: manifestURL),
              let plain = try? CryptoService.decrypt(enc, using: key) else {
            manifest = VaultManifest()
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(VaultManifest.self, from: plain) {
            manifest = decoded
        } else {
            manifest = VaultManifest()
        }
    }

    func saveManifest() throws {
        guard let key = masterKey else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let plain = try encoder.encode(manifest)
        let enc = try CryptoService.encrypt(plain, using: key)
        try enc.write(to: manifestURL, options: .atomic)
    }

    // MARK: - Queries

    var activeItems: [VaultItem] {
        manifest.items
            .filter { !$0.isDeleted }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var favoriteItems: [VaultItem] {
        activeItems.filter { $0.isFavorite }
    }

    var deletedItems: [VaultItem] {
        manifest.items
            .filter { $0.isDeleted }
            .sorted { ($0.deletedAt ?? $0.importedAt) > ($1.deletedAt ?? $1.importedAt) }
    }

    func items(in album: VaultAlbum) -> [VaultItem] {
        activeItems.filter { $0.albumIds.contains(album.id) }
    }

    var storageStats: VaultStorageStats {
        let photos = manifest.items.filter { !$0.isDeleted && $0.mediaType == .photo }
        let videos = manifest.items.filter { !$0.isDeleted && $0.mediaType == .video }
        let trash = manifest.items.filter { $0.isDeleted }
        return VaultStorageStats(
            photoCount: photos.count,
            videoCount: videos.count,
            trashCount: trash.count,
            photoBytes: photos.reduce(0) { $0 + $1.byteSize },
            videoBytes: videos.reduce(0) { $0 + $1.byteSize },
            trashBytes: trash.reduce(0) { $0 + $1.byteSize }
        )
    }

    // MARK: - Import Media

    @discardableResult
    func importImageData(_ rawData: Data, filename: String = "IMG.jpg", createdAt: Date = Date(), albumId: UUID? = nil) throws -> Bool {
        guard let key = masterKey else { return false }

        let processedData: Data
        let width: Int
        let height: Int
        let thumbData: Data

        if let uiImage = UIImage(data: rawData) {
            let normalized = uiImage.normalizedOrientation()
            width = Int(normalized.size.width * normalized.scale)
            height = Int(normalized.size.height * normalized.scale)

            if manifest.settings.stripExifOnImport,
               let stripped = normalized.jpegData(compressionQuality: 0.92) {
                processedData = stripped
            } else {
                processedData = rawData
            }
            thumbData = normalized.thumbnailData(maxPixel: 320) ?? processedData
        } else {
            processedData = rawData
            width = 0
            height = 0
            thumbData = rawData
        }

        let hash = CryptoService.sha256Hex(of: processedData)
        if manifest.items.contains(where: { $0.sha256 == hash && !$0.isDeleted }) {
            return false // Duplicate skipped
        }

        let id = UUID()
        let encBlob = try CryptoService.encrypt(processedData, using: key)
        let encThumb = try CryptoService.encrypt(thumbData, using: key)

        try encBlob.write(to: blobsDirectory.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)
        try encThumb.write(to: thumbsDirectory.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)

        let item = VaultItem(
            id: id,
            mediaType: .photo,
            createdAt: createdAt,
            importedAt: Date(),
            originalFilename: filename,
            sha256: hash,
            byteSize: Int64(processedData.count),
            albumIds: albumId.map { [$0] } ?? [],
            isFavorite: false,
            isDeleted: false,
            deletedAt: nil,
            width: width,
            height: height,
            duration: nil
        )

        manifest.items.append(item)
        try saveManifest()
        return true
    }

    @discardableResult
    func importVideoData(_ rawData: Data, filename: String = "VID.mov", createdAt: Date = Date(), albumId: UUID? = nil) throws -> Bool {
        guard let key = masterKey else { return false }

        let hash = CryptoService.sha256Hex(of: rawData)
        if manifest.items.contains(where: { $0.sha256 == hash && !$0.isDeleted }) {
            return false
        }

        // Generate thumbnail from temp file, then immediately delete temp file
        let tempURL = fileManager.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try rawData.write(to: tempURL, options: .atomic)
        defer { try? fileManager.removeItem(at: tempURL) }

        let asset = AVURLAsset(url: tempURL)
        let duration = CMTimeGetSeconds(asset.duration)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 320)

        var thumbData = Data()
        var width = 0
        var height = 0
        if let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) {
            let uiImage = UIImage(cgImage: cgImage)
            width = cgImage.width
            height = cgImage.height
            thumbData = uiImage.jpegData(compressionQuality: 0.75) ?? Data()
        }

        let id = UUID()
        let encBlob = try CryptoService.encrypt(rawData, using: key)
        try encBlob.write(to: blobsDirectory.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)
        if !thumbData.isEmpty {
            let encThumb = try CryptoService.encrypt(thumbData, using: key)
            try encThumb.write(to: thumbsDirectory.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)
        }

        let item = VaultItem(
            id: id,
            mediaType: .video,
            createdAt: createdAt,
            importedAt: Date(),
            originalFilename: filename,
            sha256: hash,
            byteSize: Int64(rawData.count),
            albumIds: albumId.map { [$0] } ?? [],
            isFavorite: false,
            isDeleted: false,
            deletedAt: nil,
            width: width,
            height: height,
            duration: duration.isFinite ? duration : nil
        )

        manifest.items.append(item)
        try saveManifest()
        return true
    }

    // MARK: - In-Memory Decryption

    func thumbnail(for item: VaultItem) -> UIImage? {
        if let cached = thumbnailCache[item.id] { return cached }
        guard let key = masterKey else { return nil }
        let url = thumbsDirectory.appendingPathComponent("\(item.id.uuidString).enc")
        guard let enc = try? Data(contentsOf: url),
              let plain = try? CryptoService.decrypt(enc, using: key),
              let image = UIImage(data: plain) else {
            return nil
        }
        thumbnailCache[item.id] = image
        return image
    }

    func decryptedImage(for item: VaultItem) -> UIImage? {
        guard let data = decryptedBlob(for: item) else { return nil }
        return UIImage(data: data)
    }

    func decryptedBlob(for item: VaultItem) -> Data? {
        guard let key = masterKey else { return nil }
        let url = blobsDirectory.appendingPathComponent("\(item.id.uuidString).enc")
        guard let enc = try? Data(contentsOf: url),
              let plain = try? CryptoService.decrypt(enc, using: key) else {
            return nil
        }
        return plain
    }

    func temporaryVideoURL(for item: VaultItem) -> URL? {
        guard item.mediaType == .video, let data = decryptedBlob(for: item) else { return nil }
        let tempURL = fileManager.temporaryDirectory.appendingPathComponent("pb_play_\(item.id.uuidString).mp4")
        do {
            try data.write(to: tempURL, options: .atomic)
            return tempURL
        } catch {
            return nil
        }
    }

    func wipeTemporaryVideo(at url: URL?) {
        guard let url = url else { return }
        try? fileManager.removeItem(at: url)
    }

    // MARK: - Item & Album Actions

    func toggleFavorite(_ item: VaultItem) {
        guard let idx = manifest.items.firstIndex(where: { $0.id == item.id }) else { return }
        manifest.items[idx].isFavorite.toggle()
        try? saveManifest()
    }

    func softDelete(_ ids: Set<UUID>) {
        let now = Date()
        for idx in manifest.items.indices where ids.contains(manifest.items[idx].id) {
            manifest.items[idx].isDeleted = true
            manifest.items[idx].deletedAt = now
        }
        try? saveManifest()
    }

    func restoreFromTrash(_ ids: Set<UUID>) {
        for idx in manifest.items.indices where ids.contains(manifest.items[idx].id) {
            manifest.items[idx].isDeleted = false
            manifest.items[idx].deletedAt = nil
        }
        try? saveManifest()
    }

    func permanentlyDelete(_ ids: Set<UUID>) {
        for id in ids {
            try? fileManager.removeItem(at: blobsDirectory.appendingPathComponent("\(id.uuidString).enc"))
            try? fileManager.removeItem(at: thumbsDirectory.appendingPathComponent("\(id.uuidString).enc"))
            thumbnailCache.removeValue(forKey: id)
        }
        manifest.items.removeAll { ids.contains($0.id) }
        try? saveManifest()
    }

    func emptyTrash() {
        let ids = Set(deletedItems.map { $0.id })
        permanentlyDelete(ids)
    }

    private func purgeExpiredTrash() {
        let expiredIds = Set(deletedItems.filter { $0.daysUntilPermanentDelete == 0 }.map { $0.id })
        if !expiredIds.isEmpty {
            permanentlyDelete(expiredIds)
        }
    }

    func createAlbum(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manifest.albums.append(VaultAlbum(id: UUID(), name: trimmed, createdAt: Date()))
        try? saveManifest()
    }

    func deleteAlbum(_ album: VaultAlbum) {
        manifest.albums.removeAll { $0.id == album.id }
        for idx in manifest.items.indices {
            manifest.items[idx].albumIds.removeAll { $0 == album.id }
        }
        try? saveManifest()
    }

    func addItems(_ ids: Set<UUID>, to album: VaultAlbum) {
        for idx in manifest.items.indices where ids.contains(manifest.items[idx].id) {
            if !manifest.items[idx].albumIds.contains(album.id) {
                manifest.items[idx].albumIds.append(album.id)
            }
        }
        try? saveManifest()
    }

    // MARK: - Export / Unhide to System Photos

    func exportToSystemPhotos(_ items: [VaultItem]) async -> Int {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return 0 }

        var exported = 0
        for item in items {
            if item.mediaType == .photo, let image = decryptedImage(for: item) {
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        PHAssetChangeRequest.creationRequestForAsset(from: image)
                    }
                    exported += 1
                } catch {}
            } else if item.mediaType == .video, let tempURL = temporaryVideoURL(for: item) {
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: tempURL)
                    }
                    exported += 1
                } catch {}
                wipeTemporaryVideo(at: tempURL)
            }
        }
        return exported
    }

    func deleteOriginalsFromSystemPhotos(localIdentifiers: [String]) async {
        guard !localIdentifiers.isEmpty else { return }
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized else { return }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: localIdentifiers, options: nil)
        guard assets.count > 0 else { return }
        try? await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        }
    }

    // MARK: - Local Encrypted ZIP Backup & Restore

    func buildEncryptedZipBackup(password: String) throws -> Data {
        guard let key = masterKey else { throw CryptoError.decryptionFailed }
        guard !manifest.items.isEmpty else { throw ZipBackupError.emptyBackup }

        var mediaBlobs: [(UUID, Data)] = []
        var thumbBlobs: [(UUID, Data)] = []

        for item in manifest.items {
            let blobURL = blobsDirectory.appendingPathComponent("\(item.id.uuidString).enc")
            if let enc = try? Data(contentsOf: blobURL),
               let plain = try? CryptoService.decrypt(enc, using: key) {
                mediaBlobs.append((item.id, plain))
            }
            let thumbURL = thumbsDirectory.appendingPathComponent("\(item.id.uuidString).enc")
            if let encT = try? Data(contentsOf: thumbURL),
               let plainT = try? CryptoService.decrypt(encT, using: key) {
                thumbBlobs.append((item.id, plainT))
            }
        }

        return try ZipBackupService.createEncryptedZip(
            manifest: manifest,
            mediaBlobs: mediaBlobs,
            thumbBlobs: thumbBlobs,
            password: password
        )
    }

    func restoreFromEncryptedZip(zipData: Data, password: String) throws -> BackupRestoreSummary {
        guard let key = masterKey else { throw CryptoError.decryptionFailed }
        let (backupManifest, mediaMap, thumbMap) = try ZipBackupService.extractEncryptedZip(
            zipData: zipData,
            password: password
        )

        var existingAlbumIds = Set(manifest.albums.map { $0.id })
        var restoredAlbums = 0
        for album in backupManifest.albums {
            if !existingAlbumIds.contains(album.id) {
                manifest.albums.append(album)
                existingAlbumIds.insert(album.id)
                restoredAlbums += 1
            }
        }

        var existingHashes = Set(manifest.items.map { $0.sha256 })
        var restoredItems = 0
        var skipped = 0

        for item in backupManifest.items {
            if existingHashes.contains(item.sha256) {
                skipped += 1
                continue
            }
            guard let plainMedia = mediaMap[item.id] else { continue }
            let encMedia = try CryptoService.encrypt(plainMedia, using: key)
            try encMedia.write(to: blobsDirectory.appendingPathComponent("\(item.id.uuidString).enc"), options: .atomic)

            if let plainThumb = thumbMap[item.id] {
                let encThumb = try CryptoService.encrypt(plainThumb, using: key)
                try encThumb.write(to: thumbsDirectory.appendingPathComponent("\(item.id.uuidString).enc"), options: .atomic)
            }

            manifest.items.append(item)
            existingHashes.insert(item.sha256)
            restoredItems += 1
        }

        try saveManifest()
        return BackupRestoreSummary(
            restoredItems: restoredItems,
            skippedDuplicates: skipped,
            restoredAlbums: restoredAlbums
        )
    }
}

// MARK: - UIImage Helpers

extension UIImage {
    func normalizedOrientation() -> UIImage {
        if imageOrientation == .up { return self }
        UIGraphicsBeginImageContextWithOptions(size, false, scale)
        draw(in: CGRect(origin: .zero, size: size))
        let normalized = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        return normalized ?? self
    }

    func thumbnailData(maxPixel: CGFloat) -> Data? {
        let maxSide = max(size.width, size.height)
        guard maxSide > 0 else { return jpegData(compressionQuality: 0.7) }
        let ratio = min(1.0, maxPixel / maxSide)
        let targetSize = CGSize(width: size.width * ratio, height: size.height * ratio)
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resized = renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: 0.75)
    }
}
