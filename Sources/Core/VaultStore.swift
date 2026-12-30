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
    @Published var isDecoySession: Bool = false
    @Published var isConfigured: Bool = false
    @Published var manifest: VaultManifest = VaultManifest()
    @Published var failedAttempts: Int = 0
    @Published var lockoutUntil: Date? = nil
    @Published var importProgressText: String? = nil
    @Published var activeDisguise: DisguiseShell = DisguiseShell(rawValue: UserDefaults.standard.string(forKey: "pb_disguise_shell") ?? "Books") ?? .books
    @Published var lastActivityDate: Date = Date()

    var activeKey: SymmetricKey?
    let thumbCache = NSCache<NSString, UIImage>()
    let fullImageCache = NSCache<NSString, UIImage>()

    let fileManager = FileManager.default

    var baseSupportURL: URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    var realVaultDirectory: URL {
        baseSupportURL.appendingPathComponent("PocketBooksVault", isDirectory: true)
    }

    var decoyVaultDirectory: URL {
        baseSupportURL.appendingPathComponent("PocketBooksDecoyVault", isDirectory: true)
    }

    var activeDirectory: URL {
        isDecoySession ? decoyVaultDirectory : realVaultDirectory
    }

    var blobsDirectory: URL { activeDirectory.appendingPathComponent("blobs", isDirectory: true) }
    var thumbsDirectory: URL { activeDirectory.appendingPathComponent("thumbs", isDirectory: true) }
    var docsDirectory: URL { activeDirectory.appendingPathComponent("docs", isDirectory: true) }
    var audioDirectory: URL { activeDirectory.appendingPathComponent("audio", isDirectory: true) }
    var musicDirectory: URL { activeDirectory.appendingPathComponent("music", isDirectory: true) }
    var intrudersDirectory: URL { realVaultDirectory.appendingPathComponent("intruders", isDirectory: true) }
    var manifestURL: URL { activeDirectory.appendingPathComponent("manifest.enc") }

    init() {
        thumbCache.countLimit = 400
        thumbCache.totalCostLimit = 60 * 1024 * 1024 // 60 MB
        fullImageCache.countLimit = 8
        fullImageCache.totalCostLimit = 90 * 1024 * 1024 // 90 MB

        ensureDirectories(for: realVaultDirectory)
        ensureDirectories(for: decoyVaultDirectory)
        isConfigured = KeychainService.load(for: .pinHash) != nil && KeychainService.load(for: .masterKey) != nil
    }

    private func ensureDirectories(for root: URL) {
        let dirs = [
            root,
            root.appendingPathComponent("blobs", isDirectory: true),
            root.appendingPathComponent("thumbs", isDirectory: true),
            root.appendingPathComponent("docs", isDirectory: true),
            root.appendingPathComponent("audio", isDirectory: true),
            root.appendingPathComponent("music", isDirectory: true),
            root.appendingPathComponent("intruders", isDirectory: true)
        ]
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

    // MARK: - Auth, Decoy Mode & Setup

    var hasDecoyPin: Bool {
        KeychainService.load(for: .decoyPinHash) != nil
    }

    var isBiometricsAllowed: Bool {
        if let keyData = KeychainService.load(for: .masterKey) {
            let key = SymmetricKey(data: keyData)
            let url = realVaultDirectory.appendingPathComponent("manifest.enc")
            if let enc = try? Data(contentsOf: url),
               let plain = try? CryptoService.decrypt(enc, using: key) {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                if let m = try? decoder.decode(VaultManifest.self, from: plain) {
                    return m.settings.faceIDEnabled
                }
            }
        }
        return true
    }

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
        let recHash = try CryptoService.hashSecret(
            recoveryPhrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
            salt: recSalt
        )

        KeychainService.save(keyData, for: .masterKey)
        KeychainService.save(pinHash, for: .pinHash)
        KeychainService.save(pinSalt, for: .pinSalt)
        KeychainService.save(recHash, for: .recoveryHash)
        KeychainService.save(recSalt, for: .recoverySalt)
        KeychainService.save(Data(secretCode.utf8), for: .secretSearchCode)

        self.isDecoySession = false
        self.activeKey = newMasterKey
        self.manifest = VaultManifest()
        try saveManifest()

        self.isConfigured = true
        self.isUnlocked = true
        self.failedAttempts = 0
        self.lockoutUntil = nil
    }

    func configureDecoyPin(_ decoyPin: String) throws {
        if let realHash = KeychainService.load(for: .pinHash),
           let realSalt = KeychainService.load(for: .pinSalt),
           let testHash = try? CryptoService.hashSecret(decoyPin, salt: realSalt),
           testHash == realHash {
            throw NSError(domain: "PocketBooks", code: 1, userInfo: [NSLocalizedDescriptionKey: "Decoy PIN must be different from your Real PIN."])
        }

        if KeychainService.load(for: .decoyMasterKey) == nil {
            let decoyKey = CryptoService.generateMasterKey()
            KeychainService.save(decoyKey.withUnsafeBytes { Data($0) }, for: .decoyMasterKey)
        }
        let salt = CryptoService.randomBytes(count: 32)
        let hash = try CryptoService.hashSecret(decoyPin, salt: salt)
        KeychainService.save(hash, for: .decoyPinHash)
        KeychainService.save(salt, for: .decoyPinSalt)
        objectWillChange.send()
    }

    func removeDecoyPin() {
        KeychainService.delete(for: .decoyPinHash)
        KeychainService.delete(for: .decoyPinSalt)
        objectWillChange.send()
    }

    func verifyPinAndUnlock(_ pin: String) -> Bool {
        if isLockedOut { return false }

        if let storedHash = KeychainService.load(for: .pinHash),
           let salt = KeychainService.load(for: .pinSalt),
           let computed = try? CryptoService.hashSecret(pin, salt: salt),
           computed == storedHash {
            return completeUnlock(decoy: false)
        }

        if let decoyHash = KeychainService.load(for: .decoyPinHash),
           let decoySalt = KeychainService.load(for: .decoyPinSalt),
           let computed = try? CryptoService.hashSecret(pin, salt: decoySalt),
           computed == decoyHash {
            return completeUnlock(decoy: true)
        }

        registerFailedAttempt(enteredCode: pin)
        return false
    }

    func verifySearchCodeAndUnlock(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isConfigured, !trimmed.isEmpty, trimmed == secretSearchCode else {
            return false
        }
        if isLockedOut { return false }
        return completeUnlock(decoy: false)
    }

    func unlockWithBiometrics() async -> Bool {
        guard isConfigured, !isLockedOut, isBiometricsAllowed else { return false }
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
                return completeUnlock(decoy: false)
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
        return completeUnlock(decoy: false)
    }

    private func completeUnlock(decoy: Bool) -> Bool {
        let keyType: KeychainService.Key = decoy ? .decoyMasterKey : .masterKey
        guard let keyData = KeychainService.load(for: keyType) else { return false }
        self.isDecoySession = decoy
        self.activeKey = SymmetricKey(data: keyData)
        ensureDirectories(for: activeDirectory)
        thumbCache.removeAllObjects()
        fullImageCache.removeAllObjects()
        loadManifest()
        purgeExpiredTrash()
        self.failedAttempts = 0
        self.lockoutUntil = nil
        self.isUnlocked = true
        return true
    }

    func lock() {
        LocalAIManager.shared.unloadModel()
        isUnlocked = false
        isDecoySession = false
        activeKey = nil
        thumbCache.removeAllObjects()
        fullImageCache.removeAllObjects()
        manifest = VaultManifest()
    }

    func updatePin(to newPin: String) throws {
        guard !isDecoySession else { return }
        let salt = CryptoService.randomBytes(count: 32)
        let hash = try CryptoService.hashSecret(newPin, salt: salt)
        KeychainService.save(hash, for: .pinHash)
        KeychainService.save(salt, for: .pinSalt)
    }

    func updateSecretSearchCode(to code: String) {
        guard !isDecoySession else { return }
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        KeychainService.save(Data(cleaned.utf8), for: .secretSearchCode)
        objectWillChange.send()
    }

    // MARK: - Intruder Selfies & Security Events

    func logSecurityEvent(_ label: String) {
        guard isUnlocked, !isDecoySession else { return }
        manifest.breakInAttempts.insert(
            BreakInAttempt(id: UUID(), timestamp: Date(), enteredCode: label, hasPhoto: false),
            at: 0
        )
        if manifest.breakInAttempts.count > 50 {
            manifest.breakInAttempts = Array(manifest.breakInAttempts.prefix(50))
        }
        try? saveManifest()
    }

    func intruderImage(for attempt: BreakInAttempt) -> UIImage? {
        guard attempt.hasPhoto, let key = activeKey else { return nil }
        let url = intrudersDirectory.appendingPathComponent("\(attempt.id.uuidString).enc")
        guard let enc = try? Data(contentsOf: url),
              let plain = try? CryptoService.decrypt(enc, using: key) else {
            return nil
        }
        return UIImage(data: plain)
    }

    private func registerFailedAttempt(enteredCode: String) {
        failedAttempts += 1
        guard let keyData = KeychainService.load(for: .masterKey) else { return }
        let key = SymmetricKey(data: keyData)
        let url = realVaultDirectory.appendingPathComponent("manifest.enc")
        guard let enc = try? Data(contentsOf: url),
              let plain = try? CryptoService.decrypt(enc, using: key) else { return }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var loaded = try? decoder.decode(VaultManifest.self, from: plain) else { return }

        let attemptId = UUID()
        let masked = String(repeating: "•", count: min(enteredCode.count, 8))
        loaded.breakInAttempts.insert(
            BreakInAttempt(id: attemptId, timestamp: Date(), enteredCode: masked, hasPhoto: false),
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

        let shouldSnapSelfie = loaded.settings.intruderSelfieEnabled && failedAttempts >= 2
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let updatedPlain = try? encoder.encode(loaded),
           let updatedEnc = try? CryptoService.encrypt(updatedPlain, using: key) {
            try? updatedEnc.write(to: url, options: .atomic)
        }

        if shouldSnapSelfie {
            let targetDir = intrudersDirectory
            IntruderCameraService.shared.captureSilentSelfie { jpegData in
                guard let jpegData = jpegData,
                      let encSelfie = try? CryptoService.encrypt(jpegData, using: key) else { return }
                try? encSelfie.write(to: targetDir.appendingPathComponent("\(attemptId.uuidString).enc"), options: .atomic)

                // Mark attempt.hasPhoto = true in encrypted manifest
                if let mEnc = try? Data(contentsOf: url),
                   let mPlain = try? CryptoService.decrypt(mEnc, using: key),
                   var mLoaded = try? decoder.decode(VaultManifest.self, from: mPlain),
                   let idx = mLoaded.breakInAttempts.firstIndex(where: { $0.id == attemptId }) {
                    mLoaded.breakInAttempts[idx].hasPhoto = true
                    if let p = try? encoder.encode(mLoaded),
                       let e = try? CryptoService.encrypt(p, using: key) {
                        try? e.write(to: url, options: .atomic)
                    }
                }
            }
        }
    }

    func wipeVaultCompletely() {
        let wasDecoy = isDecoySession
        lock()
        if wasDecoy {
            try? fileManager.removeItem(at: decoyVaultDirectory)
            ensureDirectories(for: decoyVaultDirectory)
            return
        }
        ReminderNotificationService.cancelAllReminders()
        try? fileManager.removeItem(at: realVaultDirectory)
        try? fileManager.removeItem(at: decoyVaultDirectory)
        KeychainService.deleteAll()
        ensureDirectories(for: realVaultDirectory)
        ensureDirectories(for: decoyVaultDirectory)
        isConfigured = false
        failedAttempts = 0
        lockoutUntil = nil
    }

    // MARK: - Manifest Persistence

    private func loadManifest() {
        guard let key = activeKey else { return }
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
        guard let key = activeKey else { return }
        lastActivityDate = Date()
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
        let docs = manifest.documents
        return VaultStorageStats(
            photoCount: photos.count,
            videoCount: videos.count,
            docCount: docs.count,
            trashCount: trash.count,
            photoBytes: photos.reduce(0) { $0 + $1.byteSize },
            videoBytes: videos.reduce(0) { $0 + $1.byteSize },
            docBytes: docs.reduce(0) { $0 + $1.byteSize },
            trashBytes: trash.reduce(0) { $0 + $1.byteSize }
        )
    }

    // MARK: - Encrypted Notes & PDF Documents

    func addNote(title: String, body: String) {
        let note = VaultNote(id: UUID(), title: title, body: body, updatedAt: Date(), isPinned: false)
        manifest.notes.insert(note, at: 0)
        try? saveManifest()
    }

    func updateNote(_ note: VaultNote) {
        guard let idx = manifest.notes.firstIndex(where: { $0.id == note.id }) else { return }
        var updated = note
        updated.updatedAt = Date()
        manifest.notes[idx] = updated
        try? saveManifest()
    }

    func togglePinNote(_ note: VaultNote) {
        guard let idx = manifest.notes.firstIndex(where: { $0.id == note.id }) else { return }
        manifest.notes[idx].isPinned.toggle()
        try? saveManifest()
    }

    func deleteNote(_ note: VaultNote) {
        manifest.notes.removeAll { $0.id == note.id }
        try? saveManifest()
    }

    @discardableResult
    func importDocumentDataAsync(_ rawData: Data, filename: String) async throws -> Bool {
        guard let key = activeKey else { return false }
        let existingHashes = Set(manifest.documents.map { $0.sha256 })
        let docsDir = docsDirectory

        let prepared: VaultDocument? = try await Task.detached(priority: .userInitiated) {
            let hash = CryptoService.sha256Hex(of: rawData)
            if existingHashes.contains(hash) { return nil }
            let id = UUID()
            let enc = try CryptoService.encrypt(rawData, using: key)
            try enc.write(to: docsDir.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)
            return VaultDocument(
                id: id,
                filename: filename,
                byteSize: Int64(rawData.count),
                importedAt: Date(),
                sha256: hash
            )
        }.value

        guard let doc = prepared else { return false }
        manifest.documents.insert(doc, at: 0)
        try saveManifest()
        return true
    }

    func loadDocumentDataAsync(for doc: VaultDocument) async -> Data? {
        guard let key = activeKey else { return nil }
        let url = docsDirectory.appendingPathComponent("\(doc.id.uuidString).enc")
        return await Task.detached(priority: .userInitiated) {
            guard let enc = try? Data(contentsOf: url),
                  let plain = try? CryptoService.decrypt(enc, using: key) else {
                return nil
            }
            return plain
        }.value
    }

    func deleteDocument(_ doc: VaultDocument) {
        try? fileManager.removeItem(at: docsDirectory.appendingPathComponent("\(doc.id.uuidString).enc"))
        manifest.documents.removeAll { $0.id == doc.id }
        try? saveManifest()
    }

    // MARK: - Captions, Tags & Per-Album Lock

    func updateCaptionAndTags(for itemId: UUID, caption: String, rawTags: String) {
        guard let idx = manifest.items.firstIndex(where: { $0.id == itemId }) else { return }
        let parsedTags = rawTags
            .components(separatedBy: CharacterSet(charactersIn: ", "))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { $0.hasPrefix("#") ? $0 : "#\($0)" }
        manifest.items[idx].caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        manifest.items[idx].tags = Array(NSOrderedSet(array: parsedTags)) as? [String] ?? parsedTags
        try? saveManifest()
    }

    func setAlbumLock(_ album: VaultAlbum, pin: String) throws {
        guard let idx = manifest.albums.firstIndex(where: { $0.id == album.id }) else { return }
        let salt = CryptoService.randomBytes(count: 16)
        let hash = try CryptoService.hashSecret(pin, salt: salt)
        manifest.albums[idx].isLocked = true
        manifest.albums[idx].lockPinHashBase64 = hash.base64EncodedString()
        manifest.albums[idx].lockPinSaltBase64 = salt.base64EncodedString()
        try saveManifest()
    }

    func removeAlbumLock(_ album: VaultAlbum) {
        guard let idx = manifest.albums.firstIndex(where: { $0.id == album.id }) else { return }
        manifest.albums[idx].isLocked = false
        manifest.albums[idx].lockPinHashBase64 = nil
        manifest.albums[idx].lockPinSaltBase64 = nil
        try? saveManifest()
    }

    func verifyAlbumPin(_ album: VaultAlbum, pin: String) -> Bool {
        guard album.isLocked,
              let hashB64 = album.lockPinHashBase64,
              let saltB64 = album.lockPinSaltBase64,
              let storedHash = Data(base64Encoded: hashB64),
              let salt = Data(base64Encoded: saltB64),
              let computed = try? CryptoService.hashSecret(pin, salt: salt) else {
            return !album.isLocked
        }
        return computed == storedHash
    }

    // MARK: - Async Off-Main-Thread Import

    @discardableResult
    func importImageDataAsync(
        _ rawData: Data,
        filename: String = "IMG.jpg",
        createdAt: Date = Date(),
        albumId: UUID? = nil
    ) async throws -> Bool {
        guard let key = activeKey else { return false }
        let stripExif = manifest.settings.stripExifOnImport
        let existingHashes = Set(manifest.items.filter { !$0.isDeleted }.map { $0.sha256 })
        let blobsDir = blobsDirectory
        let thumbsDir = thumbsDirectory

        let prepared: (VaultItem, UIImage?)? = try await Task.detached(priority: .userInitiated) {
            let processedData: Data
            let width: Int
            let height: Int
            let thumbData: Data
            var decodedThumb: UIImage? = nil

            if let uiImage = UIImage(data: rawData) {
                let normalized = uiImage.normalizedOrientation()
                width = Int(normalized.size.width * normalized.scale)
                height = Int(normalized.size.height * normalized.scale)

                if stripExif, let stripped = normalized.jpegData(compressionQuality: 0.90) {
                    processedData = stripped
                } else {
                    processedData = rawData
                }
                thumbData = normalized.thumbnailData(maxPixel: 300) ?? processedData
                if let tImg = UIImage(data: thumbData) {
                    decodedThumb = tImg.preparingForDisplay() ?? tImg
                }
            } else {
                processedData = rawData
                width = 0
                height = 0
                thumbData = rawData
            }

            let hash = CryptoService.sha256Hex(of: processedData)
            if existingHashes.contains(hash) { return nil }

            let id = UUID()
            let encBlob = try CryptoService.encrypt(processedData, using: key)
            let encThumb = try CryptoService.encrypt(thumbData, using: key)

            try encBlob.write(to: blobsDir.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)
            try encThumb.write(to: thumbsDir.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)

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
            return (item, decodedThumb)
        }.value

        guard let (item, decodedThumb) = prepared else { return false }
        if let t = decodedThumb {
            let cost = Int(t.size.width * t.size.height * 4)
            thumbCache.setObject(t, forKey: item.id.uuidString as NSString, cost: cost)
        }
        manifest.items.append(item)
        try saveManifest()
        return true
    }

    @discardableResult
    func importVideoDataAsync(
        _ rawData: Data,
        filename: String = "VID.mov",
        createdAt: Date = Date(),
        albumId: UUID? = nil
    ) async throws -> Bool {
        guard let key = activeKey else { return false }
        let existingHashes = Set(manifest.items.filter { !$0.isDeleted }.map { $0.sha256 })
        let blobsDir = blobsDirectory
        let thumbsDir = thumbsDirectory

        let prepared: (VaultItem, UIImage?)? = try await Task.detached(priority: .userInitiated) {
            let hash = CryptoService.sha256Hex(of: rawData)
            if existingHashes.contains(hash) { return nil }

            let fm = FileManager.default
            let tempURL = fm.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
            try rawData.write(to: tempURL, options: .atomic)
            defer { try? fm.removeItem(at: tempURL) }

            let asset = AVURLAsset(url: tempURL)
            let duration = CMTimeGetSeconds(asset.duration)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 300, height: 300)

            var thumbData = Data()
            var decodedThumb: UIImage? = nil
            var width = 0
            var height = 0
            if let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) {
                let uiImage = UIImage(cgImage: cgImage)
                width = cgImage.width
                height = cgImage.height
                thumbData = uiImage.jpegData(compressionQuality: 0.72) ?? Data()
                decodedThumb = uiImage.preparingForDisplay() ?? uiImage
            }

            let id = UUID()
            let encBlob = try CryptoService.encrypt(rawData, using: key)
            try encBlob.write(to: blobsDir.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)
            if !thumbData.isEmpty {
                let encThumb = try CryptoService.encrypt(thumbData, using: key)
                try encThumb.write(to: thumbsDir.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)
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
            return (item, decodedThumb)
        }.value

        guard let (item, decodedThumb) = prepared else { return false }
        if let t = decodedThumb {
            let cost = Int(t.size.width * t.size.height * 4)
            thumbCache.setObject(t, forKey: item.id.uuidString as NSString, cost: cost)
        }
        manifest.items.append(item)
        try saveManifest()
        return true
    }

    // MARK: - 120fps Async Decryption + NSCache + Pre-Decoding

    func cachedThumbnail(for id: UUID) -> UIImage? {
        thumbCache.object(forKey: id.uuidString as NSString)
    }

    func loadThumbnailAsync(for item: VaultItem) async -> UIImage? {
        lastActivityDate = Date()
        let cacheKey = item.id.uuidString as NSString
        if let cached = thumbCache.object(forKey: cacheKey) { return cached }
        guard let key = activeKey else { return nil }
        let url = thumbsDirectory.appendingPathComponent("\(item.id.uuidString).enc")

        let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled,
                  let enc = try? Data(contentsOf: url),
                  let plain = try? CryptoService.decrypt(enc, using: key),
                  let raw = UIImage(data: plain) else {
                return nil
            }
            return raw.preparingForDisplay() ?? raw
        }.value

        if let image = decoded {
            let cost = Int(image.size.width * image.size.height * 4)
            thumbCache.setObject(image, forKey: cacheKey, cost: cost)
        }
        return decoded
    }

    func cachedFullImage(for id: UUID) -> UIImage? {
        fullImageCache.object(forKey: id.uuidString as NSString)
    }

    func loadFullImageAsync(for item: VaultItem) async -> UIImage? {
        lastActivityDate = Date()
        let cacheKey = item.id.uuidString as NSString
        if let cached = fullImageCache.object(forKey: cacheKey) { return cached }
        guard let key = activeKey else { return nil }
        let url = blobsDirectory.appendingPathComponent("\(item.id.uuidString).enc")

        let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled,
                  let enc = try? Data(contentsOf: url),
                  let plain = try? CryptoService.decrypt(enc, using: key),
                  let raw = UIImage(data: plain) else {
                return nil
            }
            return raw.preparingForDisplay() ?? raw
        }.value

        if let image = decoded {
            let cost = Int(image.size.width * image.size.height * 4)
            fullImageCache.setObject(image, forKey: cacheKey, cost: cost)
        }
        return decoded
    }

    func prefetchNeighbors(around currentId: UUID, in items: [VaultItem]) {
        guard let idx = items.firstIndex(where: { $0.id == currentId }) else { return }
        let neighborIndices = [idx - 1, idx + 1].filter { items.indices.contains($0) }
        for nIdx in neighborIndices {
            let item = items[nIdx]
            guard item.mediaType == .photo, cachedFullImage(for: item.id) == nil else { continue }
            Task(priority: .utility) {
                _ = await self.loadFullImageAsync(for: item)
            }
        }
    }

    func temporaryVideoURLAsync(for item: VaultItem) async -> URL? {
        guard item.mediaType == .video, let key = activeKey else { return nil }
        let url = blobsDirectory.appendingPathComponent("\(item.id.uuidString).enc")
        let itemId = item.id.uuidString

        return await Task.detached(priority: .userInitiated) {
            guard let enc = try? Data(contentsOf: url),
                  let plain = try? CryptoService.decrypt(enc, using: key) else {
                return nil
            }
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("pb_play_\(itemId).mp4")
            do {
                try plain.write(to: tempURL, options: .atomic)
                return tempURL
            } catch {
                return nil
            }
        }.value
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
            thumbCache.removeObject(forKey: id.uuidString as NSString)
            fullImageCache.removeObject(forKey: id.uuidString as NSString)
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
            if item.mediaType == .photo, let image = await loadFullImageAsync(for: item) {
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        PHAssetChangeRequest.creationRequestForAsset(from: image)
                    }
                    exported += 1
                } catch {}
            } else if item.mediaType == .video, let tempURL = await temporaryVideoURLAsync(for: item) {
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

    // MARK: - Disk-Streaming Encrypted ZIP Backup & Restore (Multi-GB Safe)

    func buildEncryptedZipBackupFileAsync(password: String) async throws -> URL {
        guard let key = activeKey else { throw CryptoError.decryptionFailed }
        guard !manifest.items.isEmpty || !manifest.notes.isEmpty || !manifest.documents.isEmpty else {
            throw ZipBackupError.emptyBackup
        }

        let currentManifest = manifest
        let blobsDir = blobsDirectory
        let thumbsDir = thumbsDirectory
        let docsDir = docsDirectory
        let outURL = fileManager.temporaryDirectory.appendingPathComponent("PocketBooks_Stream_\(UUID().uuidString).zip")

        try await Task.detached(priority: .userInitiated) {
            try ZipBackupService.streamEncryptedZipToFile(
                outputURL: outURL,
                manifest: currentManifest,
                vaultKey: key,
                blobsDir: blobsDir,
                thumbsDir: thumbsDir,
                docsDir: docsDir,
                password: password
            )
        }.value

        return outURL
    }

    func restoreFromEncryptedZipFileAsync(at inputURL: URL, password: String) async throws -> BackupRestoreSummary {
        guard let key = activeKey else { throw CryptoError.decryptionFailed }
        let blobsDir = blobsDirectory
        let thumbsDir = thumbsDirectory
        let docsDir = docsDirectory
        let existingItemHashes = Set(manifest.items.map { $0.sha256 })
        let existingDocHashes = Set(manifest.documents.map { $0.sha256 })

        let (backupManifest, restoredMediaIds, restoredDocIds) = try await Task.detached(priority: .userInitiated) {
            try ZipBackupService.streamRestoreEncryptedZipFromFile(
                inputURL: inputURL,
                password: password,
                targetVaultKey: key,
                blobsDir: blobsDir,
                thumbsDir: thumbsDir,
                docsDir: docsDir,
                existingItemHashes: existingItemHashes,
                existingDocHashes: existingDocHashes
            )
        }.value

        var existingAlbumIds = Set(manifest.albums.map { $0.id })
        var restoredAlbums = 0
        for album in backupManifest.albums where !existingAlbumIds.contains(album.id) {
            manifest.albums.append(album)
            existingAlbumIds.insert(album.id)
            restoredAlbums += 1
        }

        var existingNoteIds = Set(manifest.notes.map { $0.id })
        var restoredNotes = 0
        for note in backupManifest.notes where !existingNoteIds.contains(note.id) {
            manifest.notes.append(note)
            existingNoteIds.insert(note.id)
            restoredNotes += 1
        }

        var restoredItems = 0
        var skipped = 0
        for item in backupManifest.items {
            if restoredMediaIds.contains(item.id) {
                manifest.items.append(item)
                restoredItems += 1
            } else {
                skipped += 1
            }
        }

        var restoredDocs = 0
        for doc in backupManifest.documents where restoredDocIds.contains(doc.id) {
            manifest.documents.append(doc)
            restoredDocs += 1
        }

        try saveManifest()
        return BackupRestoreSummary(
            restoredItems: restoredItems,
            skippedDuplicates: skipped,
            restoredAlbums: restoredAlbums,
            restoredNotes: restoredNotes,
            restoredDocs: restoredDocs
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
        return resized.jpegData(compressionQuality: 0.72)
    }
}
