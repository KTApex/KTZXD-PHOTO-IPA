import Foundation
import CryptoKit

enum ZipBackupError: Error, LocalizedError {
    case invalidArchive
    case missingMetadata
    case wrongPassword
    case emptyBackup

    var errorDescription: String? {
        switch self {
        case .invalidArchive: return "Invalid or corrupted ZIP backup file."
        case .missingMetadata: return "This ZIP file is not a PocketBooks encrypted backup."
        case .wrongPassword: return "Incorrect backup password."
        case .emptyBackup: return "No items, notes, or documents available to back up."
        }
    }
}

private struct BackupMeta: Codable {
    let formatVersion: Int
    let createdAt: Date
    let saltBase64: String
    let verifierEncryptedBase64: String
    let itemCount: Int
}

/// Disk-streaming pure-Swift PKZIP archive writer & reader (Store method 0, CRC-32 verified).
/// Processes one encrypted blob at a time using FileHandle so multi-GB libraries never exhaust RAM.
struct ZipBackupService {
    private static let verifierPlaintext = Data("POCKETBOOKS_BACKUP_V1_OK".utf8)

    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    private static func appendUInt16(_ data: inout Data, _ value: UInt16) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32(_ data: inout Data, _ value: UInt32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    // MARK: - Streaming ZIP Writer (Disk-backed)

    static func streamEncryptedZipToFile(
        outputURL: URL,
        manifest: VaultManifest,
        vaultKey: SymmetricKey,
        blobsDir: URL,
        thumbsDir: URL,
        docsDir: URL,
        password: String
    ) throws {
        let salt = CryptoService.randomBytes(count: 32)
        let backupKey = try CryptoService.deriveKey(from: password, salt: salt)
        let verifierEnc = try CryptoService.encrypt(verifierPlaintext, using: backupKey)

        let meta = BackupMeta(
            formatVersion: 2,
            createdAt: Date(),
            saltBase64: salt.base64EncodedString(),
            verifierEncryptedBase64: verifierEnc.base64EncodedString(),
            itemCount: manifest.items.count
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let metaData = try encoder.encode(meta)
        let manifestPlain = try encoder.encode(manifest)
        let manifestEnc = try CryptoService.encrypt(manifestPlain, using: backupKey)

        let fm = FileManager.default
        if fm.fileExists(atPath: outputURL.path) {
            try? fm.removeItem(at: outputURL)
        }
        fm.createFile(atPath: outputURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: outputURL)
        defer { try? handle.close() }

        var centralDirectory = Data()
        var currentOffset: UInt32 = 0
        var entryCount: UInt16 = 0

        func writeEntry(name: String, payload: Data) throws {
            let nameData = Data(name.utf8)
            let crc = crc32(payload)
            let size = UInt32(payload.count)
            let localOffset = currentOffset

            var localHeader = Data()
            appendUInt32(&localHeader, 0x04034B50)
            appendUInt16(&localHeader, 20)
            appendUInt16(&localHeader, 0x0800)
            appendUInt16(&localHeader, 0)
            appendUInt16(&localHeader, 0)
            appendUInt16(&localHeader, 0)
            appendUInt32(&localHeader, crc)
            appendUInt32(&localHeader, size)
            appendUInt32(&localHeader, size)
            appendUInt16(&localHeader, UInt16(nameData.count))
            appendUInt16(&localHeader, 0)
            localHeader.append(nameData)

            try handle.write(contentsOf: localHeader)
            try handle.write(contentsOf: payload)
            currentOffset += UInt32(localHeader.count + payload.count)

            appendUInt32(&centralDirectory, 0x02014B50)
            appendUInt16(&centralDirectory, 20)
            appendUInt16(&centralDirectory, 20)
            appendUInt16(&centralDirectory, 0x0800)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt32(&centralDirectory, crc)
            appendUInt32(&centralDirectory, size)
            appendUInt32(&centralDirectory, size)
            appendUInt16(&centralDirectory, UInt16(nameData.count))
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt32(&centralDirectory, 0)
            appendUInt32(&centralDirectory, localOffset)
            centralDirectory.append(nameData)
            entryCount += 1
        }

        try writeEntry(name: "backup_meta.json", payload: metaData)
        try writeEntry(name: "manifest.enc", payload: manifestEnc)

        // Stream media items one by one
        for item in manifest.items {
            try autoreleasepool {
                let blobURL = blobsDir.appendingPathComponent("\(item.id.uuidString).enc")
                if let enc = try? Data(contentsOf: blobURL),
                   let plain = try? CryptoService.decrypt(enc, using: vaultKey) {
                    let reEnc = try CryptoService.encrypt(plain, using: backupKey)
                    try writeEntry(name: "media/\(item.id.uuidString).enc", payload: reEnc)
                }
                let thumbURL = thumbsDir.appendingPathComponent("\(item.id.uuidString).enc")
                if let encT = try? Data(contentsOf: thumbURL),
                   let plainT = try? CryptoService.decrypt(encT, using: vaultKey) {
                    let reEncT = try CryptoService.encrypt(plainT, using: backupKey)
                    try writeEntry(name: "thumbs/\(item.id.uuidString).enc", payload: reEncT)
                }
            }
        }

        // Stream encrypted PDF documents one by one
        for doc in manifest.documents {
            try autoreleasepool {
                let docURL = docsDir.appendingPathComponent("\(doc.id.uuidString).enc")
                if let encD = try? Data(contentsOf: docURL),
                   let plainD = try? CryptoService.decrypt(encD, using: vaultKey) {
                    let reEncD = try CryptoService.encrypt(plainD, using: backupKey)
                    try writeEntry(name: "docs/\(doc.id.uuidString).enc", payload: reEncD)
                }
            }
        }

        let cdOffset = currentOffset
        let cdSize = UInt32(centralDirectory.count)
        try handle.write(contentsOf: centralDirectory)

        var eocd = Data()
        appendUInt32(&eocd, 0x06054B50)
        appendUInt16(&eocd, 0)
        appendUInt16(&eocd, 0)
        appendUInt16(&eocd, entryCount)
        appendUInt16(&eocd, entryCount)
        appendUInt32(&eocd, cdSize)
        appendUInt32(&eocd, cdOffset)
        appendUInt16(&eocd, 0)
        try handle.write(contentsOf: eocd)
    }

    // MARK: - Streaming ZIP Reader (Disk-backed, Low-RAM Restore)

    private struct ZipIndexEntry {
        let name: String
        let dataOffset: UInt64
        let size: Int
        let crc: UInt32
    }

    static func streamRestoreEncryptedZipFromFile(
        inputURL: URL,
        password: String,
        targetVaultKey: SymmetricKey,
        blobsDir: URL,
        thumbsDir: URL,
        docsDir: URL,
        existingItemHashes: Set<String>,
        existingDocHashes: Set<String>
    ) throws -> (VaultManifest, Set<UUID>, Set<UUID>) {
        let handle = try FileHandle(forReadingFrom: inputURL)
        defer { try? handle.close() }

        let fileSize = try handle.seekToEnd()
        guard fileSize >= 22 else { throw ZipBackupError.invalidArchive }

        var index: [String: ZipIndexEntry] = [:]
        var offset: UInt64 = 0

        while offset + 30 <= fileSize {
            try handle.seek(toOffset: offset)
            guard let header = try handle.read(upToCount: 30), header.count == 30 else { break }
            let sig = readUInt32(header, at: 0)
            if sig == 0x02014B50 || sig == 0x06054B50 { break }
            guard sig == 0x04034B50 else { throw ZipBackupError.invalidArchive }

            let method = readUInt16(header, at: 8)
            guard method == 0 else { throw ZipBackupError.invalidArchive }
            let expectedCrc = readUInt32(header, at: 14)
            let compSize = Int(readUInt32(header, at: 18))
            let nameLen = Int(readUInt16(header, at: 26))
            let extraLen = Int(readUInt16(header, at: 28))

            guard let nameData = try handle.read(upToCount: nameLen),
                  nameData.count == nameLen,
                  let name = String(data: nameData, encoding: .utf8) else {
                throw ZipBackupError.invalidArchive
            }

            let dataOffset = offset + 30 + UInt64(nameLen + extraLen)
            guard dataOffset + UInt64(compSize) <= fileSize else {
                throw ZipBackupError.invalidArchive
            }

            index[name] = ZipIndexEntry(name: name, dataOffset: dataOffset, size: compSize, crc: expectedCrc)
            offset = dataOffset + UInt64(compSize)
        }

        func readEntryData(_ name: String) throws -> Data? {
            guard let entry = index[name] else { return nil }
            try handle.seek(toOffset: entry.dataOffset)
            guard let data = try handle.read(upToCount: entry.size), data.count == entry.size else {
                throw ZipBackupError.invalidArchive
            }
            guard crc32(data) == entry.crc else { throw ZipBackupError.invalidArchive }
            return data
        }

        guard let metaData = try readEntryData("backup_meta.json"),
              let manifestEnc = try readEntryData("manifest.enc") else {
            throw ZipBackupError.missingMetadata
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let meta = try decoder.decode(BackupMeta.self, from: metaData)

        guard let salt = Data(base64Encoded: meta.saltBase64),
              let verifierEnc = Data(base64Encoded: meta.verifierEncryptedBase64) else {
            throw ZipBackupError.invalidArchive
        }

        let backupKey = try CryptoService.deriveKey(from: password, salt: salt)
        guard let decryptedVerifier = try? CryptoService.decrypt(verifierEnc, using: backupKey),
              decryptedVerifier == verifierPlaintext else {
            throw ZipBackupError.wrongPassword
        }

        let manifestPlain = try CryptoService.decrypt(manifestEnc, using: backupKey)
        let backupManifest = try decoder.decode(VaultManifest.self, from: manifestPlain)

        var restoredMediaIds: Set<UUID> = []
        var restoredDocIds: Set<UUID> = []

        // Stream media items one by one straight to encrypted vault storage
        for item in backupManifest.items where !existingItemHashes.contains(item.sha256) {
            try autoreleasepool {
                if let encBlob = try readEntryData("media/\(item.id.uuidString).enc"),
                   let plainBlob = try? CryptoService.decrypt(encBlob, using: backupKey) {
                    let reEnc = try CryptoService.encrypt(plainBlob, using: targetVaultKey)
                    try reEnc.write(to: blobsDir.appendingPathComponent("\(item.id.uuidString).enc"), options: .atomic)
                    restoredMediaIds.insert(item.id)
                }
                if let encThumb = try readEntryData("thumbs/\(item.id.uuidString).enc"),
                   let plainThumb = try? CryptoService.decrypt(encThumb, using: backupKey) {
                    let reEncT = try CryptoService.encrypt(plainThumb, using: targetVaultKey)
                    try reEncT.write(to: thumbsDir.appendingPathComponent("\(item.id.uuidString).enc"), options: .atomic)
                }
            }
        }

        // Stream encrypted PDF docs one by one
        for doc in backupManifest.documents where !existingDocHashes.contains(doc.sha256) {
            try autoreleasepool {
                if let encDoc = try readEntryData("docs/\(doc.id.uuidString).enc"),
                   let plainDoc = try? CryptoService.decrypt(encDoc, using: backupKey) {
                    let reEncD = try CryptoService.encrypt(plainDoc, using: targetVaultKey)
                    try reEncD.write(to: docsDir.appendingPathComponent("\(doc.id.uuidString).enc"), options: .atomic)
                    restoredDocIds.insert(doc.id)
                }
            }
        }

        return (backupManifest, restoredMediaIds, restoredDocIds)
    }
}
