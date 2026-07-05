//
// Copyright 2025 iSwiss / Vault.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Vault — the definitive guard that keeps the hidden dossier sync room out of the chat list.
///
/// Matching a room by name/topic/alias can miss it during the brief window right after creation, when
/// the room summary doesn't yet carry those fields. So `DossierSyncService` records the room's exact id
/// here the moment it resolves or creates it, and the home screen filters by that id — an exact, always
/// reliable match. In-memory and process-scoped (single-user app); it repopulates on the first dossier
/// push/pull after a relaunch. Parity with Android's `DossierRoomRegistry`.
@MainActor
final class DossierRoomRegistry {
    static let shared = DossierRoomRegistry()

    private var roomIDs: Set<String> = []

    func register(_ roomID: String) {
        roomIDs.insert(roomID)
    }

    func contains(_ roomID: String) -> Bool {
        roomIDs.contains(roomID)
    }
}
