//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
@preconcurrency import KeychainAccess

/// iSwiss Vault — "duress PIN" (PIN di coercizione): a second, alternative unlock PIN that, instead
/// of unlocking, triggers a wipe of the local session and returns to a clean login screen. It lets
/// someone open the app under coercion without exposing anything.
///
/// Self-contained (its own keychain service) so it doesn't touch `AppLockService` or its mock. Only
/// the PIN is stored, in the keychain, exactly like the real one.
final nonisolated class DuressPINStore {
    private let keychain: Keychain
    private let key = "duressPINCode"

    init(service: String = InfoPlistReader.main.baseBundleIdentifier + ".keychain.duress",
         accessGroup: String = InfoPlistReader.main.keychainAccessGroupIdentifier) {
        keychain = Keychain(service: service, accessGroup: accessGroup)
    }

    var hasDuressPINCode: Bool {
        (try? keychain.contains(key)) ?? false
    }

    func setDuressPINCode(_ pinCode: String) {
        do {
            try keychain.set(pinCode, key: key)
        } catch {
            MXLog.error("Failed storing the duress PIN code.")
        }
    }

    func removeDuressPINCode() {
        do {
            try keychain.remove(key)
        } catch {
            MXLog.error("Failed removing the duress PIN code.")
        }
    }

    /// True if the supplied code matches the stored duress PIN.
    func isDuressPINCode(_ pinCode: String) -> Bool {
        guard let stored = try? keychain.getString(key), !stored.isEmpty else { return false }
        return pinCode == stored
    }
}
