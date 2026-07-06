//
// Copyright 2025 iSwiss / Vault.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
@preconcurrency import MatrixRustSDK

/// Vault — mirrors the REAL dossier into a hidden personal Matrix room so it survives a phone change.
/// Parity with the Android `DossierSyncService`. Everything is already encrypted with the code-derived
/// master key before upload, so the un-encrypted room only holds ciphertext. Each artifact is an
/// `m.file` tagged by filename: `dfile_<id>` (a file blob), `dindex` (the encrypted index),
/// `dkeybundle` (the wrapped master key). Newest wins on pull. Only the real vault syncs.
final class DossierSyncService {
    private let clientProxy: ClientProxyProtocol
    private let mediaProvider: MediaProviderProtocol
    private let dossier = DossierService.shared

    private static let roomTopic = "iswiss.dossier"
    private static let aliasPrefix = "dossier_"
    private static let filePrefix = "dfile_"
    private static let indexMarker = "dindex"
    private static let keybundleMarker = "dkeybundle"
    private static let hiddenChatsMarker = "dhiddenchats"

    init(clientProxy: ClientProxyProtocol, mediaProvider: MediaProviderProtocol) {
        self.clientProxy = clientProxy
        self.mediaProvider = mediaProvider
    }

    /// Uploads the current real-vault ciphertext (blobs + index + key bundle) to the room.
    func push() async {
        guard let roomID = await ensureRoom(), let joined = await joinedRoom(roomID) else { return }
        let existing = await existingMarkers(in: joined)
        for id in dossier.entryIDs() {
            let marker = Self.filePrefix + id
            if existing.contains(marker) { continue }
            if let blob = dossier.encryptedBlob(id: id) {
                await upload(marker: marker, data: blob, to: joined)
            }
        }
        if let index = dossier.exportEncryptedIndex() {
            await upload(marker: Self.indexMarker, data: index, to: joined)
        }
        if let bundle = dossier.exportKeybundle() {
            await upload(marker: Self.keybundleMarker, data: bundle, to: joined)
        }
        // Hidden-chat list: room ids moved into the dossier, encrypted with the master key so the
        // (un-encrypted) room only holds ciphertext.
        let hidden = HiddenChatRegistry.all()
        if !hidden.isEmpty,
           let json = try? JSONSerialization.data(withJSONObject: ["rooms": Array(hidden)]),
           let sealed = dossier.encryptBytes(json) {
            await upload(marker: Self.hiddenChatsMarker, data: sealed, to: joined)
        }
    }

    /// Restores the room state into the local store (new-phone restore). Returns true if anything came back.
    func pull() async -> Bool {
        guard let roomID = await resolveRoom(), let joined = await joinedRoom(roomID) else { return false }
        let artifacts = await latestArtifacts(in: joined)
        if artifacts.isEmpty { return false }
        if let source = artifacts[Self.keybundleMarker], let data = await download(source) { dossier.importKeybundle(data) }
        if let source = artifacts[Self.indexMarker], let data = await download(source) { dossier.importEncryptedIndex(data) }
        // Hidden-chat list: merge the synced room ids into the local registry (union — hiding on
        // either device wins). Best-effort: a decrypt failure must not abort the file restore.
        if let source = artifacts[Self.hiddenChatsMarker], let data = await download(source),
           let plain = dossier.decryptBytes(data),
           let object = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
           let rooms = object["rooms"] as? [String] {
            for room in rooms { HiddenChatRegistry.register(room) }
        }
        for (marker, source) in artifacts where marker.hasPrefix(Self.filePrefix) {
            if let data = await download(source) {
                dossier.writeEncryptedBlob(id: String(marker.dropFirst(Self.filePrefix.count)), data: data)
            }
        }
        return true
    }

    /// Lightweight merge of just the hidden-chat list, so the two active phones stay in sync on
    /// every dossier open without re-downloading files. Union only (hiding on either device wins).
    func pullHiddenChats() async {
        guard let roomID = await resolveRoom(), let joined = await joinedRoom(roomID) else { return }
        guard let source = await latestArtifacts(in: joined)[Self.hiddenChatsMarker],
              let data = await download(source),
              let plain = dossier.decryptBytes(data),
              let object = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              let rooms = object["rooms"] as? [String] else { return }
        for room in rooms { HiddenChatRegistry.register(room) }
    }

    // MARK: - Room I/O

    private func upload(marker: String, data: Data, to room: JoinedRoomProxyProtocol) async {
        let temporaryURL = FileManager.default.temporaryDirectory.appendingPathComponent("vault-dossier-\(UUID().uuidString)")
        do { try data.write(to: temporaryURL) } catch { return }
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        let fileInfo = FileInfo(mimetype: "application/octet-stream", size: UInt64(data.count), thumbnailInfo: nil, thumbnailSource: nil)
        guard case let .success(mxcURL) = await clientProxy.uploadMedia(.file(fileURL: temporaryURL, fileInfo: fileInfo)) else { return }

        let content: [String: Any] = ["msgtype": "m.file",
                                      "body": marker,
                                      "url": mxcURL,
                                      "info": ["mimetype": "application/octet-stream", "size": data.count]]
        guard let json = jsonString(from: content) else { return }
        _ = await room.sendRawEvent(eventType: "m.room.message", content: json)
    }

    private func download(_ source: MediaSourceProxy) async -> Data? {
        guard case let .success(handle) = await mediaProvider.loadFileFromSource(source, filename: nil),
              let url = handle.url else { return nil }
        // Read the bytes before `handle` deinits and removes its temporary file.
        return try? Data(contentsOf: url)
    }

    private func existingMarkers(in room: JoinedRoomProxyProtocol) async -> Set<String> {
        Set(await latestArtifacts(in: room).keys.filter { $0.hasPrefix(Self.filePrefix) })
    }

    /// The most recent media source for each artifact marker found in the room timeline.
    private func latestArtifacts(in room: JoinedRoomProxyProtocol) async -> [String: MediaSourceProxy] {
        var result = [String: MediaSourceProxy]()
        for event in await dossierEvents(in: room) {
            guard let file = event.fileContent else { continue }
            let marker = file.filename
            if marker.hasPrefix(Self.filePrefix) || marker == Self.indexMarker || marker == Self.keybundleMarker || marker == Self.hiddenChatsMarker {
                result[marker] = MediaSourceProxy(source: file.source, mimeType: "application/octet-stream")
            }
        }
        return result
    }

    private func dossierEvents(in room: JoinedRoomProxyProtocol) async -> [EventTimelineItemProxy] {
        await room.subscribeForUpdates()
        for _ in 0..<8 {
            _ = await room.timeline.paginateBackwards(requestSize: 50)
            let hasEvents = room.timeline.timelineItemProvider.itemProxies.contains { if case .event = $0 { return true }; return false }
            if hasEvents, room.timeline.timelineItemProvider.paginationState.backward == .endReached { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return room.timeline.timelineItemProvider.itemProxies.compactMap { if case let .event(proxy) = $0 { return proxy }; return nil }
    }

    // MARK: - Room resolution

    private var alias: String {
        let localpart = String(clientProxy.userID.dropFirst().prefix { $0 != ":" })
        let server = clientProxy.userIDServerName ?? "iswiss.ch"
        return "#\(Self.aliasPrefix)\(localpart):\(server)"
    }

    private func resolveRoom() async -> String? {
        guard case let .success(resolved) = await clientProxy.resolveRoomAlias(alias) else { return nil }
        DossierRoomRegistry.shared.register(resolved.roomId)
        return resolved.roomId
    }

    private func ensureRoom() async -> String? {
        if let existing = await resolveRoom() { return existing }
        let localpart = String(clientProxy.userID.dropFirst().prefix { $0 != ":" })
        switch await clientProxy.createRoom(name: "Dossier",
                                            topic: Self.roomTopic,
                                            accessType: .privateUnencrypted,
                                            isSpace: false,
                                            userIDs: [],
                                            avatarURL: nil,
                                            aliasLocalPart: "\(Self.aliasPrefix)\(localpart)") {
        case .success(let roomID):
            // Record the id so the home screen hides the room from the very first update.
            DossierRoomRegistry.shared.register(roomID)
            return roomID
        case .failure: return nil
        }
    }

    private func joinedRoom(_ roomID: String) async -> JoinedRoomProxyProtocol? {
        guard case let .joined(joined) = await clientProxy.roomForIdentifier(roomID) else { return nil }
        return joined
    }

    private func jsonString(from dictionary: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: dictionary) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

private extension EventTimelineItemProxy {
    var fileContent: FileMessageContent? {
        guard case let .msgLike(msgLike) = content,
              case let .message(messageContent) = msgLike.kind,
              case let .file(fileMessageContent) = messageContent.msgType else { return nil }
        return fileMessageContent
    }
}
