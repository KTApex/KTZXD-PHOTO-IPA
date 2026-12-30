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
    var caption: String = ""
    var tags: [String] = []

    init(
        id: UUID,
        mediaType: VaultMediaType,
        createdAt: Date,
        importedAt: Date,
        originalFilename: String,
        sha256: String,
        byteSize: Int64,
        albumIds: [UUID],
        isFavorite: Bool,
        isDeleted: Bool,
        deletedAt: Date?,
        width: Int,
        height: Int,
        duration: Double?,
        caption: String = "",
        tags: [String] = []
    ) {
        self.id = id
        self.mediaType = mediaType
        self.createdAt = createdAt
        self.importedAt = importedAt
        self.originalFilename = originalFilename
        self.sha256 = sha256
        self.byteSize = byteSize
        self.albumIds = albumIds
        self.isFavorite = isFavorite
        self.isDeleted = isDeleted
        self.deletedAt = deletedAt
        self.width = width
        self.height = height
        self.duration = duration
        self.caption = caption
        self.tags = tags
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        mediaType = try c.decode(VaultMediaType.self, forKey: .mediaType)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        importedAt = try c.decode(Date.self, forKey: .importedAt)
        originalFilename = try c.decode(String.self, forKey: .originalFilename)
        sha256 = try c.decode(String.self, forKey: .sha256)
        byteSize = try c.decode(Int64.self, forKey: .byteSize)
        albumIds = try c.decodeIfPresent([UUID].self, forKey: .albumIds) ?? []
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        isDeleted = try c.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 0
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 0
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        caption = try c.decodeIfPresent(String.self, forKey: .caption) ?? ""
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
    }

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
    var isLocked: Bool = false
    var lockPinHashBase64: String? = nil
    var lockPinSaltBase64: String? = nil

    init(
        id: UUID,
        name: String,
        createdAt: Date,
        isLocked: Bool = false,
        lockPinHashBase64: String? = nil,
        lockPinSaltBase64: String? = nil
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.isLocked = isLocked
        self.lockPinHashBase64 = lockPinHashBase64
        self.lockPinSaltBase64 = lockPinSaltBase64
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        isLocked = try c.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        lockPinHashBase64 = try c.decodeIfPresent(String.self, forKey: .lockPinHashBase64)
        lockPinSaltBase64 = try c.decodeIfPresent(String.self, forKey: .lockPinSaltBase64)
    }
}

struct VaultNote: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var title: String
    var body: String
    var updatedAt: Date
    var isPinned: Bool = false
}

struct VaultDocument: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var filename: String
    let byteSize: Int64
    let importedAt: Date
    let sha256: String
}

struct BreakInAttempt: Identifiable, Codable, Equatable {
    let id: UUID
    let timestamp: Date
    let enteredCode: String
    var hasPhoto: Bool = false

    init(id: UUID, timestamp: Date, enteredCode: String, hasPhoto: Bool = false) {
        self.id = id
        self.timestamp = timestamp
        self.enteredCode = enteredCode
        self.hasPhoto = hasPhoto
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        enteredCode = try c.decode(String.self, forKey: .enteredCode)
        hasPhoto = try c.decodeIfPresent(Bool.self, forKey: .hasPhoto) ?? false
    }
}

enum SlideshowTransition: String, Codable, CaseIterable, Identifiable {
    case crossFade = "Cross-Fade"
    case kenBurns = "Ken Burns"
    case slide = "Slide"

    var id: String { rawValue }
}

enum DisguiseShell: String, Codable, CaseIterable, Identifiable {
    case books = "Books"
    case calculator = "Calculator"
    case notes = "Notes"

    var id: String { rawValue }

    var iconName: String? {
        switch self {
        case .books: return nil // Default AppIcon
        case .calculator: return "CalculatorIcon"
        case .notes: return "NotesIcon"
        }
    }
}

struct VaultContact: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var name: String
    var phone: String
    var email: String
    var note: String
    let createdAt: Date
}

struct VaultVoiceMemo: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var title: String
    let duration: Double
    let byteSize: Int64
    let createdAt: Date
}

struct VaultMusicTrack: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var title: String
    var artist: String
    let originalFilename: String
    let fileExtension: String
    let duration: Double
    let byteSize: Int64
    let sha256: String
    var playlistIds: [UUID]
    let importedAt: Date
}

struct VaultPlaylist: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var name: String
    let createdAt: Date
}

struct VaultCalendarEvent: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var title: String
    var notes: String
    var eventDate: Date
    var category: String = "Birthday"
    var repeatYearly: Bool = true
    var remindWeekBefore: Bool
    var remindDayBefore: Bool
    var remindAtTime: Bool
    var stealthNotification: Bool
    let createdAt: Date

    init(
        id: UUID,
        title: String,
        notes: String,
        eventDate: Date,
        category: String = "Birthday",
        repeatYearly: Bool = true,
        remindWeekBefore: Bool,
        remindDayBefore: Bool,
        remindAtTime: Bool,
        stealthNotification: Bool,
        createdAt: Date
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.eventDate = eventDate
        self.category = category
        self.repeatYearly = repeatYearly
        self.remindWeekBefore = remindWeekBefore
        self.remindDayBefore = remindDayBefore
        self.remindAtTime = remindAtTime
        self.stealthNotification = stealthNotification
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        eventDate = try c.decode(Date.self, forKey: .eventDate)
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "Reminder"
        repeatYearly = try c.decodeIfPresent(Bool.self, forKey: .repeatYearly) ?? false
        remindWeekBefore = try c.decodeIfPresent(Bool.self, forKey: .remindWeekBefore) ?? true
        remindDayBefore = try c.decodeIfPresent(Bool.self, forKey: .remindDayBefore) ?? true
        remindAtTime = try c.decodeIfPresent(Bool.self, forKey: .remindAtTime) ?? true
        stealthNotification = try c.decodeIfPresent(Bool.self, forKey: .stealthNotification) ?? true
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    /// Computes the next upcoming date (for yearly repeating events like birthdays on 11/13).
    var nextOccurrenceDate: Date {
        let cal = Calendar.current
        if !repeatYearly { return eventDate }
        let now = Date()
        var comps = cal.dateComponents([.month, .day, .hour, .minute], from: eventDate)
        comps.year = cal.component(.year, from: now)
        if let thisYear = cal.date(from: comps) {
            if cal.isDate(thisYear, inSameDayAs: now) || thisYear >= now {
                return thisYear
            }
            comps.year = (comps.year ?? 2026) + 1
            return cal.date(from: comps) ?? thisYear
        }
        return eventDate
    }

    var daysUntilNextOccurrence: Int {
        let cal = Calendar.current
        let startToday = cal.startOfDay(for: Date())
        let startTarget = cal.startOfDay(for: nextOccurrenceDate)
        return cal.dateComponents([.day], from: startToday, to: startTarget).day ?? 0
    }
}

struct VaultIntegrityReport {
    let totalChecked: Int
    let missingBlobs: Int
    let orphanFilesRemoved: Int
    let orphanBytesReclaimed: Int64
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
    var shakeToLock: Bool = false
    var flipFaceDownToLock: Bool = false
    var blockScreenRecording: Bool = true
    var intruderSelfieEnabled: Bool = true
    var stripExifOnImport: Bool = true
    var lockoutEnabled: Bool = true
    var selfDestructEnabled: Bool = false
    var selfDestructLimit: Int = 10
    var slideshowInterval: Double = 4.0
    var slideshowTransition: SlideshowTransition = .kenBurns
    var slideshowShuffle: Bool = false
    var slideshowLoop: Bool = true
    var slideshowShowDateOverlay: Bool = true
    var inactivityLockMinutes: Int = 0 // 0 = Off, 1, 3, 5

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        faceIDEnabled = try c.decodeIfPresent(Bool.self, forKey: .faceIDEnabled) ?? true
        autoLockOnBackground = try c.decodeIfPresent(Bool.self, forKey: .autoLockOnBackground) ?? true
        shakeToLock = try c.decodeIfPresent(Bool.self, forKey: .shakeToLock) ?? false
        flipFaceDownToLock = try c.decodeIfPresent(Bool.self, forKey: .flipFaceDownToLock) ?? false
        blockScreenRecording = try c.decodeIfPresent(Bool.self, forKey: .blockScreenRecording) ?? true
        intruderSelfieEnabled = try c.decodeIfPresent(Bool.self, forKey: .intruderSelfieEnabled) ?? true
        stripExifOnImport = try c.decodeIfPresent(Bool.self, forKey: .stripExifOnImport) ?? true
        lockoutEnabled = try c.decodeIfPresent(Bool.self, forKey: .lockoutEnabled) ?? true
        selfDestructEnabled = try c.decodeIfPresent(Bool.self, forKey: .selfDestructEnabled) ?? false
        selfDestructLimit = try c.decodeIfPresent(Int.self, forKey: .selfDestructLimit) ?? 10
        slideshowInterval = try c.decodeIfPresent(Double.self, forKey: .slideshowInterval) ?? 4.0
        slideshowTransition = try c.decodeIfPresent(SlideshowTransition.self, forKey: .slideshowTransition) ?? .kenBurns
        slideshowShuffle = try c.decodeIfPresent(Bool.self, forKey: .slideshowShuffle) ?? false
        slideshowLoop = try c.decodeIfPresent(Bool.self, forKey: .slideshowLoop) ?? true
        slideshowShowDateOverlay = try c.decodeIfPresent(Bool.self, forKey: .slideshowShowDateOverlay) ?? true
        inactivityLockMinutes = try c.decodeIfPresent(Int.self, forKey: .inactivityLockMinutes) ?? 0
    }
}

struct VaultManifest: Codable {
    var version: Int = 3
    var items: [VaultItem] = []
    var albums: [VaultAlbum] = []
    var notes: [VaultNote] = []
    var documents: [VaultDocument] = []
    var contacts: [VaultContact] = []
    var voiceMemos: [VaultVoiceMemo] = []
    var musicTracks: [VaultMusicTrack] = []
    var playlists: [VaultPlaylist] = []
    var calendarEvents: [VaultCalendarEvent] = []
    var settings: VaultSettings = VaultSettings()
    var breakInAttempts: [BreakInAttempt] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        items = try c.decodeIfPresent([VaultItem].self, forKey: .items) ?? []
        albums = try c.decodeIfPresent([VaultAlbum].self, forKey: .albums) ?? []
        notes = try c.decodeIfPresent([VaultNote].self, forKey: .notes) ?? []
        documents = try c.decodeIfPresent([VaultDocument].self, forKey: .documents) ?? []
        contacts = try c.decodeIfPresent([VaultContact].self, forKey: .contacts) ?? []
        voiceMemos = try c.decodeIfPresent([VaultVoiceMemo].self, forKey: .voiceMemos) ?? []
        musicTracks = try c.decodeIfPresent([VaultMusicTrack].self, forKey: .musicTracks) ?? []
        playlists = try c.decodeIfPresent([VaultPlaylist].self, forKey: .playlists) ?? []
        calendarEvents = try c.decodeIfPresent([VaultCalendarEvent].self, forKey: .calendarEvents) ?? []
        settings = try c.decodeIfPresent(VaultSettings.self, forKey: .settings) ?? VaultSettings()
        breakInAttempts = try c.decodeIfPresent([BreakInAttempt].self, forKey: .breakInAttempts) ?? []
    }
}

struct VaultStorageStats {
    let photoCount: Int
    let videoCount: Int
    let docCount: Int
    let trashCount: Int
    let photoBytes: Int64
    let videoBytes: Int64
    let docBytes: Int64
    let trashBytes: Int64

    var totalBytes: Int64 { photoBytes + videoBytes + docBytes + trashBytes }
}

struct BackupRestoreSummary {
    let restoredItems: Int
    let skippedDuplicates: Int
    let restoredAlbums: Int
    let restoredNotes: Int
    let restoredDocs: Int
}
