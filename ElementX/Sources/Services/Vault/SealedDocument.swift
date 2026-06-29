//
// Vault fork — "sealed document": a file encrypted with a user passphrase, interoperable with
// Vault Android's SealedDocument.kt.
//
// Container format (big-endian), mirroring Android byte-for-byte so a document sealed on one
// platform opens on the other:
//
//   offset  size  field
//   0       5     magic "VSEAL"
//   5       1     version (1)
//   6       4     Argon2 iterations (UInt32)
//   10      4     Argon2 memory in KiB (UInt32)
//   14      1     Argon2 parallelism (UInt8)
//   15      16    salt
//   31      12    AES-GCM nonce
//   43      N     AES-256-GCM ciphertext followed by the 16-byte tag
//
// Key derivation is Argon2id v1.3 (libsodium's crypto_pwhash with ALG_ARGON2ID13, which fixes
// parallelism to 1 — matching Android's default), over the UTF-8 bytes of the passphrase (the
// same conversion BouncyCastle applies to the char[] password).
//

import CryptoKit
import Foundation
import Sodium

enum SealedDocumentError: Error, Equatable {
    case wrongPassphrase
    case corrupted
    case unsupportedVersion(Int)
    case sealingFailed
}

struct SealedFile: Equatable {
    let filename: String
    let mimeType: String
    let content: Data
}

enum SealedDocument {
    /// Custom mime type that flags a sealed-document attachment on the wire.
    static let mimeType = "application/vnd.iswiss.vault-sealed"
    /// File extension (including the dot) used for sealed-document attachments.
    static let fileExtension = ".vault"

    static let defaultIterations = 3
    static let defaultMemoryKiB = 65536
    static let defaultParallelism = 1

    private static let magic: [UInt8] = Array("VSEAL".utf8)
    private static let version = 1
    private static let saltLength = 16
    private static let nonceLength = 12
    private static let keyLength = 32
    private static let tagLength = 16
    private static let headerLength = 5 + 1 + 4 + 4 + 1 + saltLength + nonceLength // 43

    private static let sodium = Sodium()

    /// Whether an attachment is a sealed document, by mime type or `.vault` extension.
    static func isSealed(mimeType: String?, fileExtension: String?) -> Bool {
        mimeType == Self.mimeType || fileExtension?.caseInsensitiveCompare("vault") == .orderedSame
    }

    // MARK: - Sealing

    static func sealFile(filename: String,
                         mimeType: String,
                         content: Data,
                         passphrase: String,
                         iterations: Int = defaultIterations,
                         memoryKiB: Int = defaultMemoryKiB,
                         parallelism: Int = defaultParallelism) throws -> Data {
        let payload = packPayload(filename: filename, mimeType: mimeType, content: content)
        return try seal(payload: payload, passphrase: passphrase, iterations: iterations, memoryKiB: memoryKiB, parallelism: parallelism)
    }

    static func openFile(container: Data, passphrase: String) -> Result<SealedFile, SealedDocumentError> {
        open(container: container, passphrase: passphrase).flatMap { payload in
            guard let file = unpackPayload(payload) else {
                return .failure(.corrupted)
            }
            return .success(file)
        }
    }

    // MARK: - Core crypto

    private static func seal(payload: Data, passphrase: String, iterations: Int, memoryKiB: Int, parallelism: Int) throws -> Data {
        let salt = randomBytes(saltLength)
        let nonceBytes = randomBytes(nonceLength)

        let key = try deriveKey(passphrase: passphrase, salt: salt, iterations: iterations, memoryKiB: memoryKiB)

        guard let nonce = try? AES.GCM.Nonce(data: Data(nonceBytes)),
              let sealedBox = try? AES.GCM.seal(payload, using: SymmetricKey(data: key), nonce: nonce) else {
            throw SealedDocumentError.sealingFailed
        }

        var container = Data()
        container.append(contentsOf: magic)
        container.append(UInt8(version))
        container.appendBigEndian(UInt32(iterations))
        container.appendBigEndian(UInt32(memoryKiB))
        container.append(UInt8(parallelism))
        container.append(contentsOf: salt)
        container.append(contentsOf: nonceBytes)
        // Java's GCM appends the tag after the ciphertext; match that layout.
        container.append(sealedBox.ciphertext)
        container.append(sealedBox.tag)
        return container
    }

    private static func open(container: Data, passphrase: String) -> Result<Data, SealedDocumentError> {
        guard container.count >= headerLength, Array(container.prefix(magic.count)) == magic else {
            return .failure(.corrupted)
        }

        var offset = magic.count
        func readByte() -> Int { defer { offset += 1 }; return Int(container[container.startIndex + offset]) }
        func readUInt32() -> Int {
            let value = container.bigEndianUInt32(at: offset)
            offset += 4
            return Int(value)
        }
        func readBytes(_ count: Int) -> Data {
            let start = container.startIndex + offset
            offset += count
            return container.subdata(in: start..<(start + count))
        }

        let version = readByte()
        guard version == Self.version else { return .failure(.unsupportedVersion(version)) }
        let iterations = readUInt32()
        let memoryKiB = readUInt32()
        _ = readByte() // parallelism — libsodium Argon2id always uses 1, matching Android's default.
        let salt = readBytes(saltLength)
        let nonceBytes = readBytes(nonceLength)
        let remaining = container.subdata(in: (container.startIndex + offset)..<container.endIndex)

        guard remaining.count >= tagLength else { return .failure(.corrupted) }
        let ciphertext = remaining.prefix(remaining.count - tagLength)
        let tag = remaining.suffix(tagLength)

        let key: SymmetricKey
        do {
            key = try deriveKey(passphrase: passphrase, salt: Array(salt), iterations: iterations, memoryKiB: memoryKiB)
        } catch {
            return .failure(.corrupted)
        }

        do {
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonceBytes), ciphertext: ciphertext, tag: tag)
            return .success(try AES.GCM.open(box, using: key))
        } catch {
            // CryptoKit throws on tag mismatch, i.e. a wrong passphrase or tampering.
            return .failure(.wrongPassphrase)
        }
    }

    private static func deriveKey(passphrase: String, salt: [UInt8], iterations: Int, memoryKiB: Int) throws -> SymmetricKey {
        guard let derived = sodium.pwHash.hash(outputLength: keyLength,
                                               passwd: Array(passphrase.utf8),
                                               salt: salt,
                                               opsLimit: iterations,
                                               memLimit: memoryKiB * 1024,
                                               alg: .Argon2ID13) else {
            throw SealedDocumentError.sealingFailed
        }
        return SymmetricKey(data: Data(derived))
    }

    // MARK: - Payload packing

    private static func packPayload(filename: String, mimeType: String, content: Data) -> Data {
        let nameBytes = Data(filename.utf8)
        let mimeBytes = Data(mimeType.utf8)
        var payload = Data()
        payload.appendBigEndian(UInt16(nameBytes.count))
        payload.append(nameBytes)
        payload.appendBigEndian(UInt16(mimeBytes.count))
        payload.append(mimeBytes)
        payload.append(content)
        return payload
    }

    private static func unpackPayload(_ payload: Data) -> SealedFile? {
        var offset = 0
        func readUInt16() -> Int? {
            guard payload.count >= offset + 2 else { return nil }
            let value = payload.bigEndianUInt16(at: offset)
            offset += 2
            return Int(value)
        }
        func readBytes(_ count: Int) -> Data? {
            guard count >= 0, payload.count >= offset + count else { return nil }
            let start = payload.startIndex + offset
            offset += count
            return payload.subdata(in: start..<(start + count))
        }

        guard let nameLength = readUInt16(), let nameData = readBytes(nameLength),
              let mimeLength = readUInt16(), let mimeData = readBytes(mimeLength) else {
            return nil
        }
        let content = payload.subdata(in: (payload.startIndex + offset)..<payload.endIndex)
        return SealedFile(filename: String(decoding: nameData, as: UTF8.self),
                          mimeType: String(decoding: mimeData, as: UTF8.self),
                          content: content)
    }

    private static func randomBytes(_ count: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return bytes
    }
}

private extension Data {
    mutating func appendBigEndian(_ value: UInt32) {
        append(contentsOf: [UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)])
    }

    mutating func appendBigEndian(_ value: UInt16) {
        append(contentsOf: [UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)])
    }

    func bigEndianUInt32(at offset: Int) -> UInt32 {
        let base = startIndex + offset
        return (UInt32(self[base]) << 24) | (UInt32(self[base + 1]) << 16) | (UInt32(self[base + 2]) << 8) | UInt32(self[base + 3])
    }

    func bigEndianUInt16(at offset: Int) -> UInt16 {
        let base = startIndex + offset
        return (UInt16(self[base]) << 8) | UInt16(self[base + 1])
    }
}
