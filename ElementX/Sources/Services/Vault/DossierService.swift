//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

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

    private func normalize(_ code: String) -> String {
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
        try? keychain.set(hash(normalize(code)), key: Key.recoveryHash)
    }

    /// Resolves a typed search string. Returns the vault to open, or nil to keep searching.
    func resolve(_ typed: String) -> DossierMode? {
        let normalized = normalize(typed)
        if normalized.isEmpty { return nil }

        let realHash = try? keychain.getString(Key.realHash)
        // Bootstrap: before any real code is set, the phrase "iswiss" opens the real vault so the
        // user can configure a code from inside.
        if realHash == nil, normalized == normalize(Self.bootstrapPhrase) {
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

    private func symmetricKey(_ mode: DossierMode) -> SymmetricKey {
        let keychainKey = mode == .real ? Key.realFileKey : Key.decoyFileKey
        if let data = try? keychain.getData(keychainKey) {
            return SymmetricKey(data: data)
        }
        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        try? keychain.set(data, key: keychainKey)
        return key
    }

    func list(_ mode: DossierMode) -> [DossierEntry] {
        let indexURL = directory(mode).appending(component: "index.json")
        guard let data = try? Data(contentsOf: indexURL),
              let entries = try? JSONDecoder().decode([DossierEntry].self, from: data) else { return [] }
        return entries.sorted { $0.addedAt > $1.addedAt }
    }

    private func writeIndex(_ entries: [DossierEntry], mode: DossierMode) {
        let indexURL = directory(mode).appending(component: "index.json")
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: indexURL)
        }
    }

    @discardableResult
    func add(_ mode: DossierMode, displayName: String, mimeType: String, content: Data) -> DossierEntry? {
        guard let sealed = try? AES.GCM.seal(content, using: symmetricKey(mode)).combined else { return nil }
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
        guard let sealed = try? AES.GCM.seal(content, using: symmetricKey(mode)).combined else { return }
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
        guard let sealed = try? Data(contentsOf: directory(mode).appending(component: "\(id).vault")),
              let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: symmetricKey(mode)) else { return nil }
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
    }
}
