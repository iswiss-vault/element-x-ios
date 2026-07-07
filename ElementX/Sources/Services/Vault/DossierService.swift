//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import CommonCrypto
import CryptoKit
import Foundation
import KeychainAccess

/// Which vault a typed code unlocks.
enum DossierMode: String, Identifiable {
    var id: String { rawValue }
    case real
    case decoy
}

/// A file stored in the dossier.
struct DossierEntry: Identifiable, Equatable, Codable {
    let id: String
    let displayName: String
    let mimeType: String
    let size: Int
    let addedAt: Double
}

/// iSwiss Vault — the hidden "Dossier riservato", ported from Android. A secret code typed into the
/// chat search opens a screen of files encrypted at rest (AES-256-GCM, key in the Keychain). Files
/// live in Application Support (excluded from backups). A separate "decoy" code opens an empty vault.
final class DossierService {
    static let shared = DossierService()

    private static let salt = "iswiss-vault-dossier-v1:"
    static let bootstrapPhrase = "iswiss"
    static let noteMimeType = "application/vnd.iswiss.dossier-note"

    private let keychain: Keychain

    private init() {
        keychain = Keychain(service: InfoPlistReader.main.baseBundleIdentifier + ".dossier",
                            accessGroup: InfoPlistReader.main.keychainAccessGroupIdentifier)
    }

    // MARK: - Codes

    private nonisolated static func normalize(_ code: String) -> String {
        code.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func hash(_ code: String) -> String {
        let digest = SHA512.hash(data: Data((Self.salt + code.trimmingCharacters(in: .whitespacesAndNewlines)).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    var isRealCodeSet: Bool { (try? keychain.getString(Key.realHash)) != nil }

    func setCode(_ mode: DossierMode, code: String?) {
        let key = mode == .real ? Key.realHash : Key.decoyHash
        guard let code, !code.isEmpty else {
            try? keychain.remove(key)
            return
        }
        try? keychain.set(hash(code), key: key)
    }

    func setRecoveryHash(_ code: String) {
        // Store the normalised form so the key can be typed case/hyphen-insensitively (matches Android).
        try? keychain.set(hash(Self.normalize(code)), key: Key.recoveryHash)
    }

    /// Resolves a typed search string. Returns the vault to open, or nil to keep searching.
    func resolve(_ typed: String) -> DossierMode? {
        let normalized = Self.normalize(typed)
        if normalized.isEmpty { return nil }

        let realHash = try? keychain.getString(Key.realHash)
        // Bootstrap: before any real code is set, the phrase "iswiss" opens the real vault so the
        // user can configure a code from inside.
        if realHash == nil, normalized == Self.normalize(Self.bootstrapPhrase) {
            return .real
        }
        let typedHash = hash(typed.trimmingCharacters(in: .whitespacesAndNewlines))
        if typedHash == realHash { return .real }
        if typedHash == (try? keychain.getString(Key.decoyHash)) { return .decoy }
        // Recovery key is matched on the normalised form (case/hyphen-insensitive).
        if hash(normalized) == (try? keychain.getString(Key.recoveryHash)) { return .real }
        return nil
    }

    func generateRecoveryKey() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        func group() -> String { String((0..<4).map { _ in alphabet.randomElement()! }) }
        let key = "\(group())-\(group())-\(group())-\(group())"
        setRecoveryHash(key)
        return key
    }

    // MARK: - Encrypted file store

    private func directory(_ mode: DossierMode) -> URL {
        let url = URL.applicationSupportBaseDirectory.appending(component: "Dossier").appending(component: mode.rawValue)
        try? FileManager.default.createDirectoryIfNeeded(at: url)
        return url
    }

    /// The REAL vault uses the portable, code-derived master key held in memory (so it can be
    /// restored on another device); the decoy stays on a device-local Keychain key. Returns nil for
    /// the real vault when it is locked — callers then fail rather than write undecryptable files.
    private func symmetricKey(_ mode: DossierMode) -> SymmetricKey? {
        if mode == .real {
            return realMasterKey
        }
        if let data = try? keychain.getData(Key.decoyFileKey) {
            return SymmetricKey(data: data)
        }
        let key = SymmetricKey(size: .bits256)
        try? keychain.set(key.withUnsafeBytes { Data($0) }, key: Key.decoyFileKey)
        return key
    }

    // MARK: - Cross-device master key (envelope encryption)

    /// In-memory master key for the unlocked real vault. Never persisted; wiped by ``lock()``.
    private var realMasterKey: SymmetricKey?

    var isRealUnlocked: Bool { realMasterKey != nil }

    func lock() { realMasterKey = nil }

    private nonisolated static let pbkdf2Iterations: UInt32 = 210_000

    /// Derives a 256-bit key-encryption key from the code (or recovery key) for this user. The salt
    /// is deterministic — SHA-256 of the user id — so the same code reproduces the KEK on any device.
    private nonisolated static func deriveKEK(code: String, userID: String) -> SymmetricKey {
        let password = Array(code.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        let salt = Array(SHA256.hash(data: Data(("iswiss-vault-dossier-kdf-v1:" + userID).utf8)))
        var derived = [UInt8](repeating: 0, count: 32)
        _ = salt.withUnsafeBufferPointer { saltPtr in
            derived.withUnsafeMutableBufferPointer { outPtr in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                     password, password.count,
                                     saltPtr.baseAddress, saltPtr.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                     Self.pbkdf2Iterations,
                                     outPtr.baseAddress, outPtr.count)
            }
        }
        return SymmetricKey(data: Data(derived))
    }

    private nonisolated static func kekFromRecovery(_ recoveryKey: String, userID: String) -> SymmetricKey {
        deriveKEK(code: normalize(recoveryKey), userID: userID)
    }

    private func keybundleURL() -> URL {
        directory(.real).appending(component: "keybundle.json")
    }

    private func readKeybundle() -> [String: String] {
        guard let data = try? Data(contentsOf: keybundleURL()),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return dict
    }

    private func writeKeybundle(_ dict: [String: String]) {
        if let data = try? JSONEncoder().encode(dict) {
            try? data.write(to: keybundleURL())
        }
    }

    /// Raw key-bundle bytes for syncing to the room (nil if none yet).
    func exportKeybundle() -> Data? { try? Data(contentsOf: keybundleURL()) }

    /// Installs a key bundle pulled from the sync room (new-phone restore).
    func importKeybundle(_ data: Data) {
        _ = directory(.real) // ensure the folder exists
        try? data.write(to: keybundleURL())
    }

    /// Sets or changes the real code: mints a master key on first use, else re-wraps the unlocked one
    /// (files are never re-encrypted). Leaves the master key unlocked. Returns false if changing the
    /// code while locked.
    @discardableResult
    func setCodeKey(code: String, userID: String) -> Bool {
        var bundle = readKeybundle()
        let master: SymmetricKey
        if bundle[Key.wrapByCode] == nil {
            master = SymmetricKey(size: .bits256)
        } else if let unlocked = realMasterKey {
            master = unlocked
        } else {
            return false
        }
        guard let wrap = try? AES.GCM.seal(master.rawData, using: Self.deriveKEK(code: code, userID: userID)).combined else { return false }
        bundle[Key.wrapByCode] = wrap.base64EncodedString()
        writeKeybundle(bundle)
        realMasterKey = master
        return true
    }

    /// Wraps the (unlocked) master key with the recovery-derived KEK too.
    @discardableResult
    func setRecoveryKeyWrap(_ recoveryKey: String, userID: String) -> Bool {
        guard let master = realMasterKey,
              let wrap = try? AES.GCM.seal(master.rawData, using: Self.kekFromRecovery(recoveryKey, userID: userID)).combined else { return false }
        var bundle = readKeybundle()
        bundle[Key.wrapByRecovery] = wrap.base64EncodedString()
        writeKeybundle(bundle)
        return true
    }

    /// Unlocks the master key from the typed code or the recovery key; returns true on success.
    @discardableResult
    func unlock(code: String, userID: String) -> Bool {
        let bundle = readKeybundle()
        if let master = Self.unwrap(bundle[Key.wrapByCode], using: Self.deriveKEK(code: code, userID: userID)) {
            realMasterKey = master
            return true
        }
        if let master = Self.unwrap(bundle[Key.wrapByRecovery], using: Self.kekFromRecovery(code, userID: userID)) {
            realMasterKey = master
            return true
        }
        return false
    }

    /// Like `unlock(code:userID:)`, but runs the deliberately slow PBKDF2 (210k iterations)
    /// off the main actor so opening the dossier never freezes the UI.
    func unlockOffMain(code: String, userID: String) async -> Bool {
        let bundle = readKeybundle()
        guard let master = await Self.deriveMasterKey(code: code,
                                                      userID: userID,
                                                      wrapByCode: bundle[Key.wrapByCode],
                                                      wrapByRecovery: bundle[Key.wrapByRecovery]) else { return false }
        realMasterKey = master
        return true
    }

    @concurrent
    private nonisolated static func deriveMasterKey(code: String,
                                                    userID: String,
                                                    wrapByCode: String?,
                                                    wrapByRecovery: String?) async -> SymmetricKey? {
        if let master = unwrap(wrapByCode, using: deriveKEK(code: code, userID: userID)) {
            return master
        }
        return unwrap(wrapByRecovery, using: kekFromRecovery(code, userID: userID))
    }

    private nonisolated static func unwrap(_ base64: String?, using kek: SymmetricKey) -> SymmetricKey? {
        guard let base64, let combined = Data(base64Encoded: base64),
              let box = try? AES.GCM.SealedBox(combined: combined),
              let raw = try? AES.GCM.open(box, using: kek) else { return nil }
        return SymmetricKey(data: raw)
    }

    func list(_ mode: DossierMode) -> [DossierEntry] {
        // The index is encrypted like the files (so syncing it to the room only ever exposes
        // ciphertext, and the file names stay private).
        let indexURL = directory(mode).appending(component: "index.json")
        guard let key = symmetricKey(mode),
              let sealed = try? Data(contentsOf: indexURL),
              let box = try? AES.GCM.SealedBox(combined: sealed),
              let data = try? AES.GCM.open(box, using: key),
              let entries = try? JSONDecoder().decode([DossierEntry].self, from: data) else { return [] }
        return entries.sorted { $0.addedAt > $1.addedAt }
    }

    private func writeIndex(_ entries: [DossierEntry], mode: DossierMode) {
        let indexURL = directory(mode).appending(component: "index.json")
        guard let key = symmetricKey(mode),
              let data = try? JSONEncoder().encode(entries),
              let sealed = try? AES.GCM.seal(data, using: key).combined else { return }
        try? sealed.write(to: indexURL)
    }

    @discardableResult
    func add(_ mode: DossierMode, displayName: String, mimeType: String, content: Data) -> DossierEntry? {
        guard let key = symmetricKey(mode), let sealed = try? AES.GCM.seal(content, using: key).combined else { return nil }
        let id = UUID().uuidString
        do {
            try sealed.write(to: directory(mode).appending(component: "\(id).vault"))
        } catch {
            MXLog.error("Failed writing dossier file: \(error)")
            return nil
        }
        let entry = DossierEntry(id: id, displayName: displayName, mimeType: mimeType, size: content.count, addedAt: Date().timeIntervalSince1970)
        writeIndex([entry] + list(mode), mode: mode)
        return entry
    }

    /// Updates an existing entry's name and content in place (used to edit encrypted notes).
    func update(_ mode: DossierMode, id: String, displayName: String, content: Data) {
        guard let key = symmetricKey(mode), let sealed = try? AES.GCM.seal(content, using: key).combined else { return }
        try? sealed.write(to: directory(mode).appending(component: "\(id).vault"))
        let updated = list(mode).map { entry -> DossierEntry in
            guard entry.id == id else { return entry }
            return DossierEntry(id: id, displayName: displayName, mimeType: entry.mimeType, size: content.count, addedAt: entry.addedAt)
        }
        writeIndex(updated, mode: mode)
    }

    /// Renames an entry without touching its encrypted content.
    func rename(_ mode: DossierMode, id: String, displayName: String) {
        let updated = list(mode).map { entry -> DossierEntry in
            guard entry.id == id else { return entry }
            return DossierEntry(id: id, displayName: displayName, mimeType: entry.mimeType, size: entry.size, addedAt: entry.addedAt)
        }
        writeIndex(updated, mode: mode)
    }

    func decrypt(_ mode: DossierMode, id: String) -> Data? {
        guard let key = symmetricKey(mode),
              let sealed = try? Data(contentsOf: directory(mode).appending(component: "\(id).vault")),
              let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return plain
    }

    // MARK: - Raw ciphertext access (for Matrix sync — no master key needed)

    /// Ids of every stored real-vault blob, from disk (so sync can run while locked).
    func entryIDs() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory(.real).path)) ?? []
        return files.filter { $0.hasSuffix(".vault") }.map { String($0.dropLast(".vault".count)) }
    }

    func encryptedBlob(id: String) -> Data? { try? Data(contentsOf: directory(.real).appending(component: "\(id).vault")) }

    func writeEncryptedBlob(id: String, data: Data) { try? data.write(to: directory(.real).appending(component: "\(id).vault")) }

    func exportEncryptedIndex() -> Data? { try? Data(contentsOf: directory(.real).appending(component: "index.json")) }

    func importEncryptedIndex(_ data: Data) { try? data.write(to: directory(.real).appending(component: "index.json")) }

    /// Encrypt/decrypt arbitrary bytes with the real vault master key (used to sync the hidden-chat list).
    func encryptBytes(_ plain: Data) -> Data? {
        guard let key = symmetricKey(.real) else { return nil }
        return try? AES.GCM.seal(plain, using: key).combined
    }

    func decryptBytes(_ payload: Data) -> Data? {
        guard let key = symmetricKey(.real),
              let box = try? AES.GCM.SealedBox(combined: payload),
              let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return plain
    }

    func delete(_ mode: DossierMode, id: String) {
        try? FileManager.default.removeItem(at: directory(mode).appending(component: "\(id).vault"))
        writeIndex(list(mode).filter { $0.id != id }, mode: mode)
    }

    private enum Key {
        static let realHash = "real_hash"
        static let decoyHash = "decoy_hash"
        static let recoveryHash = "recovery_hash"
        static let realFileKey = "real_file_key"
        static let decoyFileKey = "decoy_file_key"
        static let wrapByCode = "wrapByCode"
        static let wrapByRecovery = "wrapByRecovery"
    }
}

private extension SymmetricKey {
    var rawData: Data { withUnsafeBytes { Data($0) } }
}
