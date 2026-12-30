import Foundation
import SwiftUI
import CryptoKit
import AVFoundation
import UIKit

extension VaultStore {

    // MARK: - Disguise Shell & Alternate App Icon

    func setDisguiseShell(_ shell: DisguiseShell, applyAppIcon: Bool = true) {
        activeDisguise = shell
        UserDefaults.standard.set(shell.rawValue, forKey: "pb_disguise_shell")
        if applyAppIcon && UIApplication.shared.supportsAlternateIcons {
            UIApplication.shared.setAlternateIconName(shell.iconName) { _ in }
        }
    }

    func recordInteraction() {
        lastActivityDate = Date()
    }

    // MARK: - Private Contacts Vault

    func addContact(name: String, phone: String, email: String, note: String) {
        let contact = VaultContact(
            id: UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            phone: phone.trimmingCharacters(in: .whitespacesAndNewlines),
            email: email.trimmingCharacters(in: .whitespacesAndNewlines),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: Date()
        )
        manifest.contacts.insert(contact, at: 0)
        try? saveManifest()
    }

    func deleteContact(_ contact: VaultContact) {
        manifest.contacts.removeAll { $0.id == contact.id }
        try? saveManifest()
    }

    // MARK: - Encrypted Private Calendar & Reminders

    func addCalendarEvent(
        title: String,
        notes: String,
        eventDate: Date,
        category: String = "Birthday",
        repeatYearly: Bool = true,
        remindWeekBefore: Bool,
        remindDayBefore: Bool,
        remindAtTime: Bool,
        stealthNotification: Bool
    ) async -> Bool {
        let granted = await ReminderNotificationService.requestPermissionIfNeeded()
        let event = VaultCalendarEvent(
            id: UUID(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            eventDate: eventDate,
            category: category,
            repeatYearly: repeatYearly,
            remindWeekBefore: remindWeekBefore,
            remindDayBefore: remindDayBefore,
            remindAtTime: remindAtTime,
            stealthNotification: stealthNotification,
            createdAt: Date()
        )
        manifest.calendarEvents.append(event)
        manifest.calendarEvents.sort { $0.nextOccurrenceDate < $1.nextOccurrenceDate }
        try? saveManifest()
        if granted {
            ReminderNotificationService.scheduleReminders(for: event)
        }
        return granted
    }

    func deleteCalendarEvent(_ event: VaultCalendarEvent) {
        ReminderNotificationService.cancelReminders(for: event.id)
        manifest.calendarEvents.removeAll { $0.id == event.id }
        try? saveManifest()
    }

    // MARK: - Encrypted Voice Memos

    func importVoiceMemoAsync(from audioURL: URL, title: String, duration: Double) async throws {
        guard let key = activeKey else { return }
        let audioDir = audioDirectory
        let rawData = try Data(contentsOf: audioURL)
        let id = UUID()

        try await Task.detached(priority: .userInitiated) {
            let enc = try CryptoService.encrypt(rawData, using: key)
            try enc.write(to: audioDir.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)
        }.value

        let memo = VaultVoiceMemo(
            id: id,
            title: title.isEmpty ? "Voice Memo" : title,
            duration: duration,
            byteSize: Int64(rawData.count),
            createdAt: Date()
        )
        manifest.voiceMemos.insert(memo, at: 0)
        try saveManifest()
    }

    func temporaryAudioURLAsync(for memo: VaultVoiceMemo) async -> URL? {
        guard let key = activeKey else { return nil }
        let encURL = audioDirectory.appendingPathComponent("\(memo.id.uuidString).enc")
        let idStr = memo.id.uuidString
        return await Task.detached(priority: .userInitiated) {
            guard let enc = try? Data(contentsOf: encURL),
                  let plain = try? CryptoService.decrypt(enc, using: key) else {
                return nil
            }
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("pb_audio_\(idStr).m4a")
            do {
                try plain.write(to: temp, options: .atomic)
                return temp
            } catch {
                return nil
            }
        }.value
    }

    func deleteVoiceMemo(_ memo: VaultVoiceMemo) {
        try? fileManager.removeItem(at: audioDirectory.appendingPathComponent("\(memo.id.uuidString).enc"))
        manifest.voiceMemos.removeAll { $0.id == memo.id }
        try? saveManifest()
    }

    // MARK: - Encrypted Offline Music Vault & Playlists

    @discardableResult
    func importMusicDataAsync(_ rawData: Data, filename: String, playlistId: UUID? = nil) async throws -> Bool {
        guard let key = activeKey else { return false }
        let existingHashes = Set(manifest.musicTracks.map { $0.sha256 })
        let musicDir = musicDirectory
        let ext = (filename as NSString).pathExtension.lowercased()
        let safeExt = ext.isEmpty ? "mp3" : ext

        let prepared: VaultMusicTrack? = try await Task.detached(priority: .userInitiated) {
            let hash = CryptoService.sha256Hex(of: rawData)
            if existingHashes.contains(hash) { return nil }

            let fm = FileManager.default
            let temp = fm.temporaryDirectory.appendingPathComponent("pb_meta_\(UUID().uuidString).\(safeExt)")
            try rawData.write(to: temp, options: .atomic)
            defer { try? fm.removeItem(at: temp) }

            let asset = AVURLAsset(url: temp)
            let duration = CMTimeGetSeconds(asset.duration)
            var title = (filename as NSString).deletingPathExtension
            var artist = "Unknown Artist"
            for item in asset.commonMetadata {
                if item.commonKey == .commonKeyTitle, let s = item.stringValue, !s.isEmpty {
                    title = s
                } else if item.commonKey == .commonKeyArtist, let s = item.stringValue, !s.isEmpty {
                    artist = s
                }
            }

            let id = UUID()
            let enc = try CryptoService.encrypt(rawData, using: key)
            try enc.write(to: musicDir.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)

            return VaultMusicTrack(
                id: id,
                title: title,
                artist: artist,
                originalFilename: filename,
                fileExtension: safeExt,
                duration: duration.isFinite ? duration : 0,
                byteSize: Int64(rawData.count),
                sha256: hash,
                playlistIds: playlistId.map { [$0] } ?? [],
                importedAt: Date()
            )
        }.value

        guard let track = prepared else { return false }
        manifest.musicTracks.insert(track, at: 0)
        try saveManifest()
        return true
    }

    func temporaryMusicURLAsync(for track: VaultMusicTrack) async -> URL? {
        guard let key = activeKey else { return nil }
        let encURL = musicDirectory.appendingPathComponent("\(track.id.uuidString).enc")
        let idStr = track.id.uuidString
        let ext = track.fileExtension.isEmpty ? "mp3" : track.fileExtension
        return await Task.detached(priority: .userInitiated) {
            guard let enc = try? Data(contentsOf: encURL),
                  let plain = try? CryptoService.decrypt(enc, using: key) else {
                return nil
            }
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("pb_track_\(idStr).\(ext)")
            do {
                try plain.write(to: temp, options: .atomic)
                return temp
            } catch {
                return nil
            }
        }.value
    }

    func deleteMusicTrack(_ track: VaultMusicTrack) {
        try? fileManager.removeItem(at: musicDirectory.appendingPathComponent("\(track.id.uuidString).enc"))
        manifest.musicTracks.removeAll { $0.id == track.id }
        try? saveManifest()
    }

    func createPlaylist(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manifest.playlists.append(VaultPlaylist(id: UUID(), name: trimmed, createdAt: Date()))
        try? saveManifest()
    }

    func deletePlaylist(_ playlist: VaultPlaylist) {
        manifest.playlists.removeAll { $0.id == playlist.id }
        for idx in manifest.musicTracks.indices {
            manifest.musicTracks[idx].playlistIds.removeAll { $0 == playlist.id }
        }
        try? saveManifest()
    }

    func addTrack(_ track: VaultMusicTrack, to playlist: VaultPlaylist) {
        guard let idx = manifest.musicTracks.firstIndex(where: { $0.id == track.id }) else { return }
        if !manifest.musicTracks[idx].playlistIds.contains(playlist.id) {
            manifest.musicTracks[idx].playlistIds.append(playlist.id)
            try? saveManifest()
        }
    }

    // MARK: - HEVC 1080p Video Compression (Space Saver)

    func compressVideoToHEVCAsync(_ item: VaultItem) async throws -> Int64 {
        guard item.mediaType == .video, let key = activeKey else { return 0 }
        guard let srcURL = await temporaryVideoURLAsync(for: item) else {
            throw CryptoError.decryptionFailed
        }
        defer { wipeTemporaryVideo(at: srcURL) }

        let outURL = fileManager.temporaryDirectory.appendingPathComponent("pb_hevc_\(item.id.uuidString).mp4")
        try? fileManager.removeItem(at: outURL)
        defer { try? fileManager.removeItem(at: outURL) }

        let asset = AVURLAsset(url: srcURL)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHEVC1920x1080)
                ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else {
            throw NSError(domain: "PocketBooks", code: 2, userInfo: [NSLocalizedDescriptionKey: "Video compression not supported for this file."])
        }
        exporter.outputURL = outURL
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            exporter.exportAsynchronously {
                continuation.resume()
            }
        }
        guard exporter.status == .completed,
              let compressedData = try? Data(contentsOf: outURL) else {
            throw NSError(domain: "PocketBooks", code: 3, userInfo: [NSLocalizedDescriptionKey: exporter.error?.localizedDescription ?? "Compression failed."])
        }

        let oldSize = item.byteSize
        let newSize = Int64(compressedData.count)
        guard newSize < oldSize else {
            return 0 // Already smaller than compressed output
        }

        let blobDest = blobsDirectory.appendingPathComponent("\(item.id.uuidString).enc")
        let newHash = CryptoService.sha256Hex(of: compressedData)
        try await Task.detached(priority: .userInitiated) {
            let enc = try CryptoService.encrypt(compressedData, using: key)
            try enc.write(to: blobDest, options: .atomic)
        }.value

        if let idx = manifest.items.firstIndex(where: { $0.id == item.id }) {
            let old = manifest.items[idx]
            manifest.items[idx] = VaultItem(
                id: old.id,
                mediaType: old.mediaType,
                createdAt: old.createdAt,
                importedAt: old.importedAt,
                originalFilename: old.originalFilename,
                sha256: newHash,
                byteSize: newSize,
                albumIds: old.albumIds,
                isFavorite: old.isFavorite,
                isDeleted: old.isDeleted,
                deletedAt: old.deletedAt,
                width: old.width,
                height: old.height,
                duration: old.duration,
                caption: old.caption,
                tags: old.tags
            )
            try saveManifest()
        }

        return oldSize - newSize
    }

    // MARK: - Storage Cleaner & Integrity Check

    func runIntegrityScanAndCleanOrphans() -> VaultIntegrityReport {
        let validItemIds = Set(manifest.items.map { $0.id.uuidString })
        let validDocIds = Set(manifest.documents.map { $0.id.uuidString })
        let validAudioIds = Set(manifest.voiceMemos.map { $0.id.uuidString })

        var missing = 0
        for item in manifest.items {
            let path = blobsDirectory.appendingPathComponent("\(item.id.uuidString).enc").path
            if !fileManager.fileExists(atPath: path) {
                missing += 1
            }
        }

        var orphanCount = 0
        var orphanBytes: Int64 = 0

        func sweep(_ dir: URL, valid: Set<String>) {
            guard let files = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return }
            for file in files {
                let stem = file.deletingPathExtension().lastPathComponent
                if !valid.contains(stem) {
                    let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    try? fileManager.removeItem(at: file)
                    orphanCount += 1
                    orphanBytes += Int64(size)
                }
            }
        }

        sweep(blobsDirectory, valid: validItemIds)
        sweep(thumbsDirectory, valid: validItemIds)
        sweep(docsDirectory, valid: validDocIds)
        sweep(audioDirectory, valid: validAudioIds)

        return VaultIntegrityReport(
            totalChecked: manifest.items.count + manifest.documents.count + manifest.voiceMemos.count,
            missingBlobs: missing,
            orphanFilesRemoved: orphanCount,
            orphanBytesReclaimed: orphanBytes
        )
    }

    // MARK: - Decoy Vault Auto-Populate Helper

    func populateDecoyVaultWithHarmlessSamplesAsync() async throws -> Int {
        guard let decoyKeyData = KeychainService.load(for: .decoyMasterKey) else {
            throw NSError(domain: "PocketBooks", code: 4, userInfo: [NSLocalizedDescriptionKey: "Set a Decoy PIN first before populating the Decoy Vault."])
        }
        let decoyKey = SymmetricKey(data: decoyKeyData)
        let decoyRoot = decoyVaultDirectory
        let decoyBlobs = decoyRoot.appendingPathComponent("blobs", isDirectory: true)
        let decoyThumbs = decoyRoot.appendingPathComponent("thumbs", isDirectory: true)
        let decoyManifestURL = decoyRoot.appendingPathComponent("manifest.enc")

        let palettes: [(String, UIColor, UIColor)] = [
            ("Sunset_Coast.jpg", UIColor.systemOrange, UIColor.systemPink),
            ("Mountain_Mist.jpg", UIColor.systemTeal, UIColor.systemIndigo),
            ("Forest_Trail.jpg", UIColor.systemGreen, UIColor.systemMint),
            ("Night_Sky.jpg", UIColor.systemBlue, UIColor.black),
            ("Desert_Dunes.jpg", UIColor.systemYellow, UIColor.systemBrown),
            ("Ocean_Horizon.jpg", UIColor.systemCyan, UIColor.systemBlue)
        ]

        return try await Task.detached(priority: .userInitiated) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            var decoyManifest = VaultManifest()
            if let enc = try? Data(contentsOf: decoyManifestURL),
               let plain = try? CryptoService.decrypt(enc, using: decoyKey),
               let loaded = try? decoder.decode(VaultManifest.self, from: plain) {
                decoyManifest = loaded
            }

            var added = 0
            for (index, (name, top, bottom)) in palettes.enumerated() {
                if decoyManifest.items.contains(where: { $0.originalFilename == name }) { continue }
                let size = CGSize(width: 900, height: 1200)
                let renderer = UIGraphicsImageRenderer(size: size)
                let img = renderer.image { ctx in
                    let cgColors = [top.cgColor, bottom.cgColor] as CFArray
                    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: [0, 1]) {
                        ctx.cgContext.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
                    }
                    // Minimal scenic sun/moon circle
                    UIColor.white.withAlphaComponent(0.25).setFill()
                    ctx.cgContext.fillEllipse(in: CGRect(x: 310, y: 260, width: 280, height: 280))
                }
                guard let jpeg = img.jpegData(compressionQuality: 0.85),
                      let thumb = img.thumbnailData(maxPixel: 300) else { continue }
                let id = UUID()
                let encBlob = try CryptoService.encrypt(jpeg, using: decoyKey)
                let encThumb = try CryptoService.encrypt(thumb, using: decoyKey)
                try encBlob.write(to: decoyBlobs.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)
                try encThumb.write(to: decoyThumbs.appendingPathComponent("\(id.uuidString).enc"), options: .atomic)

                decoyManifest.items.append(VaultItem(
                    id: id,
                    mediaType: .photo,
                    createdAt: Date().addingTimeInterval(Double(-index * 86400 * 4)),
                    importedAt: Date(),
                    originalFilename: name,
                    sha256: CryptoService.sha256Hex(of: jpeg),
                    byteSize: Int64(jpeg.count),
                    albumIds: [],
                    isFavorite: index == 0,
                    isDeleted: false,
                    deletedAt: nil,
                    width: 900,
                    height: 1200,
                    duration: nil,
                    caption: "Wallpaper",
                    tags: ["#wallpaper"]
                ))
                added += 1
            }

            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let plainM = try encoder.encode(decoyManifest)
            let encM = try CryptoService.encrypt(plainM, using: decoyKey)
            try encM.write(to: decoyManifestURL, options: .atomic)
            return added
        }.value
    }

    // MARK: - WebDAV / NAS Encrypted Backup Sync

    func uploadBackupToWebDAVAsync(
        endpointURLString: String,
        username: String,
        webdavPassword: String,
        backupPassword: String
    ) async throws -> String {
        guard let baseURL = URL(string: endpointURLString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = baseURL.scheme, (scheme == "http" || scheme == "https") else {
            throw NSError(domain: "PocketBooks", code: 5, userInfo: [NSLocalizedDescriptionKey: "Invalid WebDAV URL (must start with http:// or https://)."])
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmm"
        let filename = "PocketBooks_Backup_\(formatter.string(from: Date())).zip"
        let targetURL = baseURL.appendingPathComponent(filename)

        let zipURL = try await buildEncryptedZipBackupFileAsync(password: backupPassword)
        defer { try? fileManager.removeItem(at: zipURL) }

        var request = URLRequest(url: targetURL)
        request.httpMethod = "PUT"
        request.setValue("application/zip", forHTTPHeaderField: "Content-Type")
        if !username.isEmpty || !webdavPassword.isEmpty {
            let authRaw = "\(username):\(webdavPassword)"
            let authB64 = Data(authRaw.utf8).base64EncodedString()
            request.setValue("Basic \(authB64)", forHTTPHeaderField: "Authorization")
        }

        let (_, response) = try await URLSession.shared.upload(for: request, fromFile: zipURL)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "PocketBooks", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "WebDAV server returned HTTP \(http.statusCode)."])
        }
        return filename
    }
}
