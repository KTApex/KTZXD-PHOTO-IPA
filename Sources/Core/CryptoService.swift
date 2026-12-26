import Foundation
import CryptoKit
import CommonCrypto

enum CryptoError: Error, LocalizedError {
    case keyDerivationFailed
    case encryptionFailed
    case decryptionFailed
    case invalidData

    var errorDescription: String? {
        switch self {
        case .keyDerivationFailed: return "Key derivation failed."
        case .encryptionFailed: return "Encryption failed."
        case .decryptionFailed: return "Decryption failed. Check your password or key."
        case .invalidData: return "Corrupted or invalid encrypted data."
        }
    }
}

struct CryptoService {
    static func randomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return Data(bytes)
    }

    static func generateMasterKey() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }

    static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func deriveKey(from password: String, salt: Data, iterations: UInt32 = 120_000) throws -> SymmetricKey {
        guard let passwordData = password.data(using: .utf8) else {
            throw CryptoError.keyDerivationFailed
        }
        var derivedBytes = [UInt8](repeating: 0, count: 32)
        let status = derivedBytes.withUnsafeMutableBytes { derivedPtr in
            salt.withUnsafeBytes { saltPtr in
                passwordData.withUnsafeBytes { passPtr in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passPtr.baseAddress?.assumingMemoryBound(to: Int8.self),
                        passwordData.count,
                        saltPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterations,
                        derivedPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        32
                    )
                }
            }
        }
        guard status == kCCSuccess else {
            throw CryptoError.keyDerivationFailed
        }
        return SymmetricKey(data: Data(derivedBytes))
    }

    static func hashSecret(_ secret: String, salt: Data) throws -> Data {
        let key = try deriveKey(from: secret, salt: salt)
        return key.withUnsafeBytes { Data($0) }
    }

    static func encrypt(_ data: Data, using key: SymmetricKey) throws -> Data {
        let sealedBox = try AES.GCM.seal(data, using: key)
        guard let combined = sealedBox.combined else {
            throw CryptoError.encryptionFailed
        }
        return combined
    }

    static func decrypt(_ data: Data, using key: SymmetricKey) throws -> Data {
        do {
            let sealedBox = try AES.GCM.SealedBox(combined: data)
            return try AES.GCM.open(sealedBox, using: key)
        } catch {
            throw CryptoError.decryptionFailed
        }
    }

    private static let recoveryWordList: [String] = [
        "amber", "anchor", "apple", "arctic", "arrow", "atlas", "autumn", "badge",
        "bamboo", "beacon", "birch", "breeze", "bridge", "bronze", "canyon", "cedar",
        "cinder", "cipher", "clover", "cobalt", "comet", "compass", "copper", "coral",
        "crane", "crystal", "cypress", "dawn", "delta", "desert", "drift", "dune",
        "echo", "ember", "falcon", "fern", "flint", "forest", "frost", "garden",
        "glacier", "granite", "harbor", "harvest", "hazel", "horizon", "indigo", "island",
        "ivory", "jasper", "jungle", "kestrel", "lagoon", "lantern", "laurel", "ledger",
        "linden", "lotus", "lunar", "maple", "marble", "meadow", "mercury", "meteor",
        "mist", "monarch", "mosaic", "nebula", "nectar", "north", "oak", "obsidian",
        "olive", "onyx", "opal", "orbit", "orchid", "osprey", "otter", "pacific",
        "palm", "panther", "pebble", "pelican", "pepper", "phoenix", "pine", "planet",
        "plaza", "polar", "poplar", "prism", "quartz", "quill", "raven", "redwood",
        "reef", "ridge", "river", "robin", "saffron", "sage", "sapphire", "scarlet",
        "sequoia", "shadow", "shell", "sierra", "silver", "slate", "solar", "sparrow",
        "spruce", "star", "stone", "storm", "summit", "sunset", "swift", "timber",
        "topaz", "trail", "tundra", "valley", "velvet", "verge", "violet", "voyage",
        "walnut", "wave", "willow", "winter", "zephyr", "zenith"
    ]

    static func generateRecoveryPhrase(wordCount: Int = 12) -> String {
        var words: [String] = []
        let count = recoveryWordList.count
        for _ in 0..<wordCount {
            let rand = randomBytes(count: 2)
            let value = Int(rand[0]) << 8 | Int(rand[1])
            words.append(recoveryWordList[value % count])
        }
        return words.joined(separator: " ")
    }
}
