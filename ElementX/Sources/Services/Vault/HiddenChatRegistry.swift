//
// Copyright 2025 iSwiss / Vault.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// iSwiss Vault — the rooms the user moved into the hidden dossier as "chat riservate".
///
/// A hidden chat must stay invisible even while the dossier is LOCKED (chat list, search,
/// notifications, calls), so the ids can't live inside the encrypted dossier store. They sit in the
/// app-group defaults — ids only, no content — because the NSE runs in its own process and needs
/// them to silence pushes. Hiding is per-device/per-user; the other member keeps a normal chat.
nonisolated enum HiddenChatRegistry {
    private static let key = "vault.hiddenChats.roomIDs"

    private static var store: UserDefaults? { UserDefaults(suiteName: AppSettings.suiteName) }

    static func all() -> Set<String> {
        Set(store?.stringArray(forKey: key) ?? [])
    }

    static func contains(_ roomID: String) -> Bool {
        all().contains(roomID)
    }

    static func register(_ roomID: String) {
        store?.set(Array(all().union([roomID])), forKey: key)
    }

    static func unregister(_ roomID: String) {
        store?.set(Array(all().subtracting([roomID])), forKey: key)
    }
}
