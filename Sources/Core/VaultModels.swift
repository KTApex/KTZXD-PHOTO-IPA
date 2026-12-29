import Foundation

enum VaultMediaType: String, Codable {
    case photo
    case video
}

struct VaultItem: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    let mediaType: VaultMediaType
    let createdAt: Date
    let importedAt: Date
    var originalFilename: String
    let sha256: String
    let byteSize: Int64
    var albumIds: [UUID]
    var isFavorite: Bool
    var isDeleted: Bool
    var deletedAt: Date?
    var width: Int
    var height: Int
    var duration: Double?

    var daysUntilPermanentDelete: Int {
        guard let deletedAt = deletedAt else { return 30 }
        let elapsed = Calendar.current.dateComponents([.day], from: deletedAt, to: Date()).day ?? 0
        return max(0, 30 - elapsed)
    }
}

struct VaultAlbum: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var name: String
    let createdAt: Date
}

struct BreakInAttempt: Identifiable, Codable, Equatable {
    let id: UUID
    let timestamp: Date
    let enteredCode: String
}

enum SlideshowTransition: String, Codable, CaseIterable, Identifiable {
    case crossFade = "Cross-Fade"
    case kenBurns = "Ken Burns"
    case slide = "Slide"

    var id: String { rawValue }
}

enum VaultSortOrder: String, Codable, CaseIterable, Identifiable {
    case newest = "Newest First"
    case oldest = "Oldest First"
    case largest = "Largest First"

    var id: String { rawValue }
}

struct VaultSettings: Codable, Equatable {
    var faceIDEnabled: Bool = true
    var autoLockOnBackground: Bool = true
    var shakeToLock: Bool = true
    var flipFaceDownToLock: Bool = true
    var stripExifOnImport: Bool = true
    var lockoutEnabled: Bool = true
    var selfDestructEnabled: Bool = false
    var selfDestructLimit: Int = 10
    var slideshowInterval: Double = 4.0
    var slideshowTransition: SlideshowTransition = .kenBurns
    var slideshowShuffle: Bool = false
    var slideshowLoop: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        faceIDEnabled = try c.decodeIfPresent(Bool.self, forKey: .faceIDEnabled) ?? true
        autoLockOnBackground = try c.decodeIfPresent(Bool.self, forKey: .autoLockOnBackground) ?? true
        shakeToLock = try c.decodeIfPresent(Bool.self, forKey: .shakeToLock) ?? true
        flipFaceDownToLock = try c.decodeIfPresent(Bool.self, forKey: .flipFaceDownToLock) ?? true
        stripExifOnImport = try c.decodeIfPresent(Bool.self, forKey: .stripExifOnImport) ?? true
        lockoutEnabled = try c.decodeIfPresent(Bool.self, forKey: .lockoutEnabled) ?? true
        selfDestructEnabled = try c.decodeIfPresent(Bool.self, forKey: .selfDestructEnabled) ?? false
        selfDestructLimit = try c.decodeIfPresent(Int.self, forKey: .selfDestructLimit) ?? 10
        slideshowInterval = try c.decodeIfPresent(Double.self, forKey: .slideshowInterval) ?? 4.0
        slideshowTransition = try c.decodeIfPresent(SlideshowTransition.self, forKey: .slideshowTransition) ?? .kenBurns
        slideshowShuffle = try c.decodeIfPresent(Bool.self, forKey: .slideshowShuffle) ?? false
        slideshowLoop = try c.decodeIfPresent(Bool.self, forKey: .slideshowLoop) ?? true
    }
}

struct VaultManifest: Codable {
    var version: Int = 1
    var items: [VaultItem] = []
    var albums: [VaultAlbum] = []
    var settings: VaultSettings = VaultSettings()
    var breakInAttempts: [BreakInAttempt] = []
}

struct VaultStorageStats {
    let photoCount: Int
    let videoCount: Int
    let trashCount: Int
    let photoBytes: Int64
    let videoBytes: Int64
    let trashBytes: Int64

    var totalBytes: Int64 { photoBytes + videoBytes + trashBytes }
}

struct BackupRestoreSummary {
    let restoredItems: Int
    let skippedDuplicates: Int
    let restoredAlbums: Int
}
