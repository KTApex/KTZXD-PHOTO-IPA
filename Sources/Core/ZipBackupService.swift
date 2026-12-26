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
        case .emptyBackup: return "No items available to back up."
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

struct ZipEntry {
    let name: String
    let data: Data
}

/// Pure-Swift standard PKZIP archive reader/writer (Store method 0, CRC-32 verified).
/// Every payload inside the ZIP is AES-256-GCM encrypted using PBKDF2-derived key from the backup password.
struct ZipBackupService {
    private static let verifierPlaintext = Data("POCKETBOOKS_BACKUP_V1_OK".utf8)

    static func createEncryptedZip(
        manifest: VaultManifest,
        mediaBlobs: [(UUID, Data)],
        thumbBlobs: [(UUID, Data)],
        password: String
    ) throws -> Data {
        let salt = CryptoService.randomBytes(count: 32)
        let backupKey = try CryptoService.deriveKey(from: password, salt: salt)
        let verifierEnc = try CryptoService.encrypt(verifierPlaintext, using: backupKey)

        let meta = BackupMeta(
            formatVersion: 1,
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

        var entries: [ZipEntry] = [
            ZipEntry(name: "backup_meta.json", data: metaData),
            ZipEntry(name: "manifest.enc", data: manifestEnc)
        ]

        for (id, plainMedia) in mediaBlobs {
            let enc = try CryptoService.encrypt(plainMedia, using: backupKey)
            entries.append(ZipEntry(name: "media/\(id.uuidString).enc", data: enc))
        }

        for (id, plainThumb) in thumbBlobs {
            let enc = try CryptoService.encrypt(plainThumb, using: backupKey)
            entries.append(ZipEntry(name: "thumbs/\(id.uuidString).enc", data: enc))
        }

        return buildZip(entries: entries)
    }

    static func extractEncryptedZip(
        zipData: Data,
        password: String
    ) throws -> (VaultManifest, [UUID: Data], [UUID: Data]) {
        let entries = try parseZip(data: zipData)
        var map: [String: Data] = [:]
        for entry in entries {
            map[entry.name] = entry.data
        }

        guard let metaData = map["backup_meta.json"],
              let manifestEnc = map["manifest.enc"] else {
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
        let manifest = try decoder.decode(VaultManifest.self, from: manifestPlain)

        var mediaMap: [UUID: Data] = [:]
        var thumbMap: [UUID: Data] = [:]

        for item in manifest.items {
            if let encBlob = map["media/\(item.id.uuidString).enc"],
               let decBlob = try? CryptoService.decrypt(encBlob, using: backupKey) {
                mediaMap[item.id] = decBlob
            }
            if let encThumb = map["thumbs/\(item.id.uuidString).enc"],
               let decThumb = try? CryptoService.decrypt(encThumb, using: backupKey) {
                thumbMap[item.id] = decThumb
            }
        }

        return (manifest, mediaMap, thumbMap)
    }

    // MARK: - Standard PKZIP Writer / Reader (Store method)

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

    private static func buildZip(entries: [ZipEntry]) -> Data {
        var output = Data()
        var centralDirectory = Data()

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let localHeaderOffset = UInt32(output.count)

            // Local file header
            appendUInt32(&output, 0x04034B50)
            appendUInt16(&output, 20) // version needed
            appendUInt16(&output, 0x0800) // UTF-8 flag
            appendUInt16(&output, 0) // store
            appendUInt16(&output, 0) // mod time
            appendUInt16(&output, 0) // mod date
            appendUInt32(&output, crc)
            appendUInt32(&output, size)
            appendUInt32(&output, size)
            appendUInt16(&output, UInt16(nameData.count))
            appendUInt16(&output, 0) // extra length
            output.append(nameData)
            output.append(entry.data)

            // Central directory header
            appendUInt32(&centralDirectory, 0x02014B50)
            appendUInt16(&centralDirectory, 20) // version made by
            appendUInt16(&centralDirectory, 20) // version needed
            appendUInt16(&centralDirectory, 0x0800) // UTF-8
            appendUInt16(&centralDirectory, 0) // store
            appendUInt16(&centralDirectory, 0) // mod time
            appendUInt16(&centralDirectory, 0) // mod date
            appendUInt32(&centralDirectory, crc)
            appendUInt32(&centralDirectory, size)
            appendUInt32(&centralDirectory, size)
            appendUInt16(&centralDirectory, UInt16(nameData.count))
            appendUInt16(&centralDirectory, 0) // extra
            appendUInt16(&centralDirectory, 0) // comment
            appendUInt16(&centralDirectory, 0) // disk start
            appendUInt16(&centralDirectory, 0) // internal attrs
            appendUInt32(&centralDirectory, 0) // external attrs
            appendUInt32(&centralDirectory, localHeaderOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(output.count)
        let cdSize = UInt32(centralDirectory.count)
        output.append(centralDirectory)

        // End of Central Directory Record
        appendUInt32(&output, 0x06054B50)
        appendUInt16(&output, 0) // disk number
        appendUInt16(&output, 0) // cd start disk
        appendUInt16(&output, UInt16(entries.count))
        appendUInt16(&output, UInt16(entries.count))
        appendUInt32(&output, cdSize)
        appendUInt32(&output, cdOffset)
        appendUInt16(&output, 0) // comment length

        return output
    }

    private static func parseZip(data: Data) throws -> [ZipEntry] {
        guard data.count >= 22 else { throw ZipBackupError.invalidArchive }
        var entries: [ZipEntry] = []
        var offset = 0

        while offset + 30 <= data.count {
            let sig = readUInt32(data, at: offset)
            if sig == 0x02014B50 || sig == 0x06054B50 {
                break
            }
            guard sig == 0x04034B50 else {
                throw ZipBackupError.invalidArchive
            }
            let compressionMethod = readUInt16(data, at: offset + 8)
            guard compressionMethod == 0 else {
                throw ZipBackupError.invalidArchive
            }
            let expectedCrc = readUInt32(data, at: offset + 14)
            let compSize = Int(readUInt32(data, at: offset + 18))
            let nameLen = Int(readUInt16(data, at: offset + 26))
            let extraLen = Int(readUInt16(data, at: offset + 28))

            let nameStart = offset + 30
            let dataStart = nameStart + nameLen + extraLen
            let dataEnd = dataStart + compSize

            guard dataEnd <= data.count else {
                throw ZipBackupError.invalidArchive
            }

            let nameData = data.subdata(in: nameStart..<(nameStart + nameLen))
            guard let name = String(data: nameData, encoding: .utf8) else {
                throw ZipBackupError.invalidArchive
            }
            let entryData = data.subdata(in: dataStart..<dataEnd)
            guard crc32(entryData) == expectedCrc else {
                throw ZipBackupError.invalidArchive
            }

            entries.append(ZipEntry(name: name, data: entryData))
            offset = dataEnd
        }

        return entries
    }
}
