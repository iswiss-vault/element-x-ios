//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
@preconcurrency import MatrixRustSDK

/// One photo or video of a story sequence.
struct VaultStoryPage: Identifiable, Equatable {
    let id: String
    let eventID: String?
    let source: MediaSourceProxy
    let caption: String?
    let timestamp: Date
    var isHighlighted = false
    var isVideo = false
    /// Playback length in seconds for video pages (photos use the fixed 6s window).
    var duration: TimeInterval?
}

/// A reply someone left under the user's story (text message in the stories room).
struct VaultStoryComment: Identifiable, Equatable {
    let id: String
    let authorID: String
    let authorName: String
    let avatarURL: URL?
    let text: String
    let timestamp: Date
}

/// A contact's active story sequence.
struct VaultContactStory: Identifiable, Equatable {
    var id: String { roomID }
    let roomID: String
    let authorID: String
    let authorName: String?
    let authorAvatarURL: URL?
    let pages: [VaultStoryPage]
    let comments: [VaultStoryComment]
    let seen: Bool
}

/// A person who viewed your story (for the clickable "seen by" list).
struct VaultSeenBy: Equatable, Identifiable {
    var id: String { userID }
    let userID: String
    let name: String
    let avatarURL: URL?
    /// The emoji this viewer reacted with, if any (shown in the activity sheet, Instagram-style).
    var reaction: String?
}

/// An emoji reaction received on your story, with how many people sent it.
struct VaultReaction: Equatable, Identifiable {
    var id: String { emoji }
    let emoji: String
    let count: Int
}

/// Everything the stories strip needs, loaded in one pass.
struct VaultStoriesSnapshot: Equatable {
    var myPages: [VaultStoryPage] = []
    var myStoriesRoomID: String?
    var mySeenBy: [VaultSeenBy] = []
    var myReactions: [VaultReaction] = []
    var myComments: [VaultStoryComment] = []
    var contacts: [VaultContactStory] = []
}

// sourcery: AutoMockable
protocol VaultStoriesServiceProtocol {
    /// Last persisted strip for instant display at launch, before the live `snapshot()` completes.
    func cachedSnapshot() -> VaultStoriesSnapshot?
    func snapshot() async -> VaultStoriesSnapshot
    func postStory(imageData: Data, mimeType: String, caption: String?) async -> Bool
    func postVideoStory(fileURL: URL, mimeType: String, duration: TimeInterval, caption: String?) async -> Bool
    func markSeen(roomID: String, eventID: String, timestamp: Date) async
    func react(roomID: String, eventID: String, emoji: String) async
    func reply(toStoryIn roomID: String, text: String) async -> Bool
    func toggleHighlight(roomID: String, eventID: String) async
}

/// Vault — Telegram-style ephemeral stories on plain Matrix, at parity with the Android fork:
/// each user has a personal stories room (alias `#stories_<localpart>:<server>`, topic
/// `iswiss.stories`) where every story is an `m.image` carrying an `iswiss.story` block.
/// Stories are "active" for 24h; read receipts drive the "seen by" list.
final class VaultStoriesService: VaultStoriesServiceProtocol {
    static let roomTopic = "iswiss.stories"
    static let roomName = "Le mie storie"
    static let aliasPrefix = "#stories_"
    static let activeWindow: TimeInterval = 24 * 60 * 60
    /// Sentinel reaction key the author puts on their own story to pin it to "In evidenza" (Highlights).
    /// Contacts read it to keep the story visible past 24h; it is hidden from the normal reaction UI.
    static let highlightKey = "iswiss.highlight"

    private let clientProxy: ClientProxyProtocol

    init(clientProxy: ClientProxyProtocol) {
        self.clientProxy = clientProxy
    }

    static func isStoriesRoom(canonicalAlias: String?) -> Bool {
        canonicalAlias?.hasPrefix(aliasPrefix) == true
    }

    static func isStoriesRoom(_ summary: RoomSummary) -> Bool {
        // Sliding sync's room-list view often omits topic and canonical alias (they arrive only
        // once the room is subscribed), so those checks miss a joined stories room the user never
        // opened and it leaks into the chat list. The fixed name is the reliable signal.
        summary.name == roomName || summary.topic == roomTopic || isStoriesRoom(canonicalAlias: summary.canonicalAlias)
    }

    // MARK: - Reading

    func snapshot() async -> VaultStoriesSnapshot {
        var snapshot = VaultStoriesSnapshot()
        // Contacts load in parallel with the own-story block, not after it.
        async let loadedContacts = contactStories()

        if let myRoomID = await resolveMyStoriesRoom(),
           let joined = await joinedRoom(myRoomID) {
            snapshot.myStoriesRoomID = myRoomID
            let events = await storyEvents(in: joined)
            let now = Date()
            let myStories = events.filter { $0.isOwn && $0.hasStoryMedia && (now.timeIntervalSince($0.timestamp) < Self.activeWindow || $0.isHighlighted) }
                .sorted { $0.timestamp < $1.timestamp }
            snapshot.myPages = myStories.compactMap { $0.storyPage }

            if let baseline = myStories.first?.timestamp {
                let relevant = events.filter { $0.timestamp >= baseline }
                let seenByIDs = Set(relevant.flatMap { Array($0.readReceipts.keys) }).subtracting([clientProxy.userID])
                var reactionTotals = [String: Int]()
                var reactionByUser = [String: [String]]()
                for event in myStories {
                    for reaction in event.reactionSenders {
                        reactionTotals[reaction.key, default: 0] += reaction.senders.count
                        for sender in reaction.senders where reactionByUser[sender, default: []].contains(reaction.key) == false {
                            reactionByUser[sender, default: []].append(reaction.key)
                        }
                    }
                }
                snapshot.myReactions = reactionTotals.sorted { $0.value > $1.value }.map { VaultReaction(emoji: $0.key, count: $0.value) }
                var viewers = await seenViewers(for: Array(seenByIDs.union(reactionByUser.keys)))
                for index in viewers.indices { viewers[index].reaction = reactionByUser[viewers[index].userID]?.joined(separator: " ") }
                snapshot.mySeenBy = viewers
                snapshot.myComments = await comments(from: relevant)
            }
        }

        snapshot.contacts = await loadedContacts
        persist(snapshot)
        return snapshot
    }

    private func contactStories() async -> [VaultContactStory] {
        let summaries = clientProxy.roomSummaryProvider.roomListPublisher.value

        // Deterministic discovery: for every DM partner, resolve their stories room by alias
        // (works even before joining), plus any stories room already visible in the summaries.
        var roomIDs = [String]()
        let myRoomID = await resolveMyStoriesRoom()
        for summary in summaries where Self.isStoriesRoom(summary) && summary.id != myRoomID {
            roomIDs.append(summary.id)
        }
        let partners = Set(summaries.filter(\.isDirect).compactMap { $0.heroes.first?.userID }).subtracting([clientProxy.userID])
        let aliases = partners.compactMap { partner -> String? in
            let localpart = String(partner.dropFirst().prefix { $0 != ":" })
            let server = String(partner.drop { $0 != ":" }.dropFirst())
            let alias = "#stories_\(localpart):\(server)"
            return alias == myStoriesAlias ? nil : alias
        }
        // The awaits overlap on the network even though everything stays on the main actor,
        // which is all the parallelism we need.
        let resolvedRoomIDs = await withTaskGroup(of: String?.self) { group in
            for alias in aliases {
                group.addTask { await self.resolveStoriesRoomID(for: alias) }
            }
            var roomIDs = [String]()
            for await roomID in group {
                if let roomID { roomIDs.append(roomID) }
            }
            return roomIDs
        }
        roomIDs.append(contentsOf: resolvedRoomIDs)

        let uniqueRoomIDs = Array(Set(roomIDs))
        MXLog.info("Stories: candidate contact rooms: \(uniqueRoomIDs.joined(separator: ", "))")
        // Read every room concurrently: a sequential sweep makes the last contact's ring show up
        // seconds after the first, which reads as "the strip loads late" on the home screen.
        let contacts = await withTaskGroup(of: VaultContactStory?.self) { group in
            for roomID in uniqueRoomIDs {
                group.addTask { await self.contactStory(in: roomID) }
            }
            var stories = [VaultContactStory]()
            for await story in group {
                if let story { stories.append(story) }
            }
            return stories
        }
        // One entry per author: a contact may have a stale second stories room (e.g. the
        // pre-migration encrypted one) — keep the room with the most recent story.
        let deduped = Dictionary(grouping: contacts, by: \.authorID).values.compactMap { group in
            group.max { ($0.pages.last?.timestamp ?? .distantPast) < ($1.pages.last?.timestamp ?? .distantPast) }
        }
        MXLog.info("Stories: built \(deduped.count) contact entries (authors: \(deduped.map(\.authorID).joined(separator: ", ")))")
        return deduped.sorted { ($0.pages.last?.timestamp ?? .distantPast) > ($1.pages.last?.timestamp ?? .distantPast) }
    }

    /// The client proxy isn't Sendable — resolve through this helper so it never leaves
    /// the main actor when running lookups in parallel.
    private func resolveStoriesRoomID(for alias: String) async -> String? {
        guard case let .success(resolved) = await clientProxy.resolveRoomAlias(alias) else { return nil }
        return resolved.roomId
    }

    private func contactStory(in roomID: String) async -> VaultContactStory? {
        // Invites to stories rooms are hidden from the chat list, join silently.
        if case .invited = await clientProxy.roomForIdentifier(roomID) {
            _ = await clientProxy.joinRoom(roomID, via: [])
        }
        guard let joined = await joinedRoom(roomID) else { return nil }
        let events = await storyEvents(in: joined)
        let now = Date()
        let pagesEvents = events.filter { !$0.isOwn && $0.hasStoryMedia && (now.timeIntervalSince($0.timestamp) < Self.activeWindow || $0.isHighlighted) }
            .sorted { $0.timestamp < $1.timestamp }
        MXLog.info("Stories: contact room \(roomID) → \(pagesEvents.count) active pages")
        guard !pagesEvents.isEmpty, let authorID = pagesEvents.first?.sender.id else { return nil }

        let newestTimestamp = pagesEvents.map(\.timestamp).max() ?? now
        let seen = seenUpTo(roomID) >= newestTimestamp || events
            .filter { $0.timestamp >= newestTimestamp }
            .contains { $0.readReceipts.keys.contains(clientProxy.userID) }

        let profile = try? await clientProxy.profile(for: authorID).get()
        let baseline = pagesEvents.first?.timestamp ?? now
        let roomComments = await comments(from: events.filter { $0.timestamp >= baseline })
        return VaultContactStory(roomID: roomID,
                                 authorID: authorID,
                                 authorName: profile?.displayName ?? pagesEvents.first?.sender.displayName,
                                 authorAvatarURL: profile?.avatarURL,
                                 pages: pagesEvents.compactMap(\.storyPage),
                                 comments: roomComments,
                                 seen: seen)
    }

    private func storyEvents(in room: JoinedRoomProxyProtocol) async -> [EventTimelineItemProxy] {
        await room.subscribeForUpdates()
        // Items arrive asynchronously after subscription. Membership events land first, so waiting
        // for just any event can miss a story that is still paginating in — poll until an image
        // shows up, or until the start of the room is reached (definitively no stories). Anything
        // less lets a slow refresh replace a visible story ring with nothing.
        var events = [EventTimelineItemProxy]()
        for _ in 0..<12 {
            _ = await room.timeline.paginateBackwards(requestSize: 50)
            events = room.timeline.timelineItemProvider.itemProxies.compactMap { item in
                if case let .event(eventProxy) = item { return eventProxy }
                return nil
            }
            if events.contains(where: { $0.hasStoryMedia }) { break }
            if !events.isEmpty, room.timeline.timelineItemProvider.paginationState.backward == .endReached { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        MXLog.info("Stories: room \(room.id) timeline has \(events.count) events, \(events.count(where: { $0.hasStoryMedia })) story medias")
        return events
    }

    private func comments(from events: [EventTimelineItemProxy]) async -> [VaultStoryComment] {
        var comments = [VaultStoryComment]()
        for event in events {
            guard let text = event.textBody else { continue }
            let name = event.sender.displayName ?? String(event.sender.id.dropFirst().prefix { $0 != ":" })
            comments.append(VaultStoryComment(id: event.id.eventID ?? UUID().uuidString,
                                              authorID: event.sender.id,
                                              authorName: name,
                                              avatarURL: event.sender.avatarURL,
                                              text: text,
                                              timestamp: event.timestamp))
        }
        return comments
    }

    private func seenViewers(for userIDs: [String]) async -> [VaultSeenBy] {
        var viewers = [VaultSeenBy]()
        for userID in userIDs {
            let profile = try? await clientProxy.profile(for: userID).get()
            let name = profile?.displayName ?? String(userID.dropFirst().prefix { $0 != ":" })
            viewers.append(VaultSeenBy(userID: userID, name: name, avatarURL: profile?.avatarURL))
        }
        return viewers
    }

    // MARK: - Posting

    func postStory(imageData: Data, mimeType: String, caption: String?) async -> Bool {
        let temporaryURL = FileManager.default.temporaryDirectory.appendingPathComponent("vault-story-\(UUID().uuidString).jpg")
        do {
            try imageData.write(to: temporaryURL)
        } catch {
            MXLog.error("Failed writing story image to disk: \(error)")
            return false
        }
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        let fileInfo = FileInfo(mimetype: mimeType, size: UInt64(imageData.count), thumbnailInfo: nil, thumbnailSource: nil)
        guard case let .success(mxcURL) = await clientProxy.uploadMedia(.file(fileURL: temporaryURL, fileInfo: fileInfo)) else {
            MXLog.error("Failed uploading story media")
            return false
        }

        guard let roomID = await ensureMyStoriesRoom(), let joined = await joinedRoom(roomID) else {
            MXLog.error("Failed resolving the stories room")
            return false
        }

        let now = Date().timeIntervalSince1970 * 1000
        let content: [String: Any] = ["msgtype": "m.image",
                                      "body": caption?.isEmpty == false ? caption! : "Storia",
                                      "url": mxcURL,
                                      "info": ["mimetype": mimeType],
                                      "iswiss.story": ["posted_at": Int(now),
                                                       "expires_at": Int(now + Self.activeWindow * 1000)]]
        guard let json = jsonString(from: content) else { return false }

        switch await joined.sendRawEvent(eventType: "m.room.message", content: json) {
        case .success:
            MXLog.info("Story published to Matrix room \(roomID)")
            return true
        case .failure(let error):
            MXLog.error("Failed publishing story: \(error)")
            return false
        }
    }

    func postVideoStory(fileURL: URL, mimeType: String, duration: TimeInterval, caption: String?) async -> Bool {
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? UInt64) ?? 0
        let fileInfo = FileInfo(mimetype: mimeType, size: fileSize, thumbnailInfo: nil, thumbnailSource: nil)
        guard case let .success(mxcURL) = await clientProxy.uploadMedia(.file(fileURL: fileURL, fileInfo: fileInfo)) else {
            MXLog.error("Failed uploading story video")
            return false
        }

        guard let roomID = await ensureMyStoriesRoom(), let joined = await joinedRoom(roomID) else {
            MXLog.error("Failed resolving the stories room")
            return false
        }

        let now = Date().timeIntervalSince1970 * 1000
        let content: [String: Any] = ["msgtype": "m.video",
                                      "body": caption?.isEmpty == false ? caption! : "Storia",
                                      "url": mxcURL,
                                      "info": ["mimetype": mimeType,
                                               "duration": Int(duration * 1000)],
                                      "iswiss.story": ["posted_at": Int(now),
                                                       "expires_at": Int(now + Self.activeWindow * 1000)]]
        guard let json = jsonString(from: content) else { return false }

        switch await joined.sendRawEvent(eventType: "m.room.message", content: json) {
        case .success:
            MXLog.info("Video story published to Matrix room \(roomID)")
            return true
        case .failure(let error):
            MXLog.error("Failed publishing video story: \(error)")
            return false
        }
    }

    // MARK: - Engagement

    func markSeen(roomID: String, eventID: String, timestamp: Date) async {
        // The SDK doesn't surface our own read receipt back in the timeline, so the "seen"
        // ring state is tracked locally too (Instagram-style: grey once every page was viewed).
        recordSeen(roomID, timestamp: timestamp)
        guard let joined = await joinedRoom(roomID) else { return }
        _ = await joined.timeline.sendReadReceipt(for: eventID, type: .read)
    }

    func react(roomID: String, eventID: String, emoji: String) async {
        guard let joined = await joinedRoom(roomID) else { return }
        let content: [String: Any] = ["m.relates_to": ["rel_type": "m.annotation",
                                                       "event_id": eventID,
                                                       "key": emoji]]
        guard let json = jsonString(from: content) else { return }
        _ = await joined.sendRawEvent(eventType: "m.reaction", content: json)
    }

    func reply(toStoryIn roomID: String, text: String) async -> Bool {
        guard let joined = await joinedRoom(roomID) else { return false }
        let content: [String: Any] = ["msgtype": "m.text", "body": text]
        guard let json = jsonString(from: content) else { return false }
        return await joined.sendRawEvent(eventType: "m.room.message", content: json).isSuccess
    }

    func toggleHighlight(roomID: String, eventID: String) async {
        guard let joined = await joinedRoom(roomID) else { return }
        _ = await joined.timeline.toggleReaction(Self.highlightKey, to: .eventID(eventID))
    }

    // MARK: - Rooms

    private var myStoriesAlias: String {
        let localpart = String(clientProxy.userID.dropFirst().prefix { $0 != ":" })
        let server = clientProxy.userIDServerName ?? "iswiss.ch"
        return "\(Self.aliasPrefix.dropFirst())\(localpart):\(server)".prefixedWithHash
    }

    private func resolveMyStoriesRoom() async -> String? {
        guard case let .success(resolved) = await clientProxy.resolveRoomAlias(myStoriesAlias) else { return nil }
        return resolved.roomId
    }

    private func ensureMyStoriesRoom() async -> String? {
        if let existing = await resolveMyStoriesRoom() { return existing }

        let localpart = String(clientProxy.userID.dropFirst().prefix { $0 != ":" })
        let contacts = clientProxy.roomSummaryProvider.roomListPublisher.value
            .filter { $0.isDirect && !VaultStoriesService.isStoriesRoom(canonicalAlias: $0.canonicalAlias) }
            .compactMap { $0.heroes.first?.userID }
        let uniqueContacts = Array(Set(contacts))

        // Stories rooms are readable by contacts, so they must NOT be encrypted — otherwise Android
        // (and cross-device reads) can't decrypt the story events.
        switch await clientProxy.createRoom(name: "Le mie storie",
                                            topic: Self.roomTopic,
                                            accessType: .privateUnencrypted,
                                            isSpace: false,
                                            userIDs: uniqueContacts,
                                            avatarURL: nil,
                                            aliasLocalPart: "stories_\(localpart)") {
        case .success(let roomID):
            return roomID
        case .failure(let error):
            MXLog.error("Failed creating the stories room: \(error)")
            return nil
        }
    }

    // MARK: - Local seen tracking

    private static let seenDefaultsKey = "vault.stories.seenUpTo"

    /// The newest story page timestamp the user has viewed in this room, tracked on-device.
    private func seenUpTo(_ roomID: String) -> Date {
        let stored = (UserDefaults.standard.dictionary(forKey: Self.seenDefaultsKey) ?? [:])
            .compactMapValues { $0 as? TimeInterval }
        return Date(timeIntervalSince1970: stored[roomID] ?? 0)
    }

    private func recordSeen(_ roomID: String, timestamp: Date) {
        var stored = (UserDefaults.standard.dictionary(forKey: Self.seenDefaultsKey) ?? [:])
            .compactMapValues { $0 as? TimeInterval }
        guard timestamp.timeIntervalSince1970 > (stored[roomID] ?? 0) else { return }
        stored[roomID] = timestamp.timeIntervalSince1970
        UserDefaults.standard.set(stored, forKey: Self.seenDefaultsKey)
    }

    // MARK: - On-disk cache

    /// The strip is rebuilt from the Matrix sync on every cold start, so the contacts' rings only
    /// appear once the sliding-sync room-list is populated and each stories room paginated in — a
    /// visible "loads late" gap. We persist the last snapshot per account and show it immediately at
    /// launch (own ring too), then the live refresh replaces it. Media are stored as their mxc URL
    /// and rebuilt via `MediaSourceProxy(url:)`; comments aren't cached (rings don't need them).
    private struct CachedSnapshot: Codable {
        struct Page: Codable {
            let id: String
            let eventID: String?
            let url: String
            let mimeType: String?
            let caption: String?
            let timestamp: Date
            let isHighlighted: Bool
            let isVideo: Bool
            let duration: TimeInterval?
        }

        struct Contact: Codable {
            let roomID: String
            let authorID: String
            let authorName: String?
            let authorAvatarURL: URL?
            let pages: [Page]
            let seen: Bool
        }

        var myPages: [Page] = []
        var myStoriesRoomID: String?
        var contacts: [Contact] = []
    }

    private var cacheURL: URL? {
        guard let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let safeUserID = clientProxy.userID.replacingOccurrences(of: "[^A-Za-z0-9]", with: "_", options: .regularExpression)
        return directory.appendingPathComponent("vault-stories-\(safeUserID).json")
    }

    /// Last persisted strip, ready to show at launch. Expired pages are dropped at read time so a
    /// stale cache never surfaces a story that is no longer active.
    func cachedSnapshot() -> VaultStoriesSnapshot? {
        guard let cacheURL, let data = try? Data(contentsOf: cacheURL),
              let cached = try? JSONDecoder().decode(CachedSnapshot.self, from: data) else { return nil }
        let now = Date()

        func decode(_ pages: [CachedSnapshot.Page]) -> [VaultStoryPage] {
            pages.compactMap { page in
                guard now.timeIntervalSince(page.timestamp) < Self.activeWindow || page.isHighlighted,
                      let mediaURL = URL(string: page.url),
                      let source = try? MediaSourceProxy(url: mediaURL, mimeType: page.mimeType) else { return nil }
                return VaultStoryPage(id: page.id, eventID: page.eventID, source: source, caption: page.caption,
                                      timestamp: page.timestamp, isHighlighted: page.isHighlighted, isVideo: page.isVideo, duration: page.duration)
            }
        }

        var snapshot = VaultStoriesSnapshot()
        snapshot.myStoriesRoomID = cached.myStoriesRoomID
        snapshot.myPages = decode(cached.myPages)
        snapshot.contacts = cached.contacts.compactMap { contact in
            let pages = decode(contact.pages)
            guard !pages.isEmpty else { return nil }
            return VaultContactStory(roomID: contact.roomID, authorID: contact.authorID, authorName: contact.authorName,
                                     authorAvatarURL: contact.authorAvatarURL, pages: pages, comments: [], seen: contact.seen)
        }
        return snapshot
    }

    private func persist(_ snapshot: VaultStoriesSnapshot) {
        guard let cacheURL else { return }

        func encode(_ pages: [VaultStoryPage]) -> [CachedSnapshot.Page] {
            pages.map { page in
                CachedSnapshot.Page(id: page.id, eventID: page.eventID, url: page.source.url?.absoluteString ?? "", mimeType: page.source.mimeType,
                                    caption: page.caption, timestamp: page.timestamp, isHighlighted: page.isHighlighted, isVideo: page.isVideo, duration: page.duration)
            }
        }

        let cached = CachedSnapshot(myPages: encode(snapshot.myPages),
                                    myStoriesRoomID: snapshot.myStoriesRoomID,
                                    contacts: snapshot.contacts.map { contact in
                                        CachedSnapshot.Contact(roomID: contact.roomID, authorID: contact.authorID, authorName: contact.authorName,
                                                               authorAvatarURL: contact.authorAvatarURL, pages: encode(contact.pages), seen: contact.seen)
                                    })
        guard let data = try? JSONEncoder().encode(cached) else { return }
        try? data.write(to: cacheURL, options: .atomic)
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

private extension String {
    var prefixedWithHash: String { hasPrefix("#") ? self : "#\(self)" }
}

private extension EventTimelineItemProxy {
    var imageContent: ImageMessageContent? {
        guard case let .msgLike(msgLike) = content,
              case let .message(messageContent) = msgLike.kind,
              case let .image(imageMessageContent) = messageContent.msgType else { return nil }
        return imageMessageContent
    }

    var videoContent: VideoMessageContent? {
        guard case let .msgLike(msgLike) = content,
              case let .message(messageContent) = msgLike.kind,
              case let .video(videoMessageContent) = messageContent.msgType else { return nil }
        return videoMessageContent
    }

    /// Whether the event is a story page (photo or video).
    var hasStoryMedia: Bool {
        imageContent != nil || videoContent != nil
    }

    var textBody: String? {
        guard case let .msgLike(msgLike) = content,
              case let .message(messageContent) = msgLike.kind,
              case let .text(textMessageContent) = messageContent.msgType else { return nil }
        return textMessageContent.body
    }

    /// Emoji reactions aggregated on this event (key → the users who sent it), excluding the
    /// invisible "In evidenza" sentinel.
    var reactionSenders: [(key: String, senders: [String])] {
        guard case let .msgLike(msgLike) = content else { return [] }
        return msgLike.reactions
            .filter { $0.key != VaultStoriesService.highlightKey }
            .map { ($0.key, $0.senders.map(\.senderId)) }
    }

    /// Whether this story has been pinned to the author's Highlights.
    var isHighlighted: Bool {
        guard case let .msgLike(msgLike) = content else { return false }
        return msgLike.reactions.contains { $0.key == VaultStoriesService.highlightKey }
    }

    var storyPage: VaultStoryPage? {
        if let imageContent {
            // Android puts the caption in the m.image body; the SDK surfaces that as `filename`.
            let caption = imageContent.caption ?? (imageContent.filename == "Storia" ? nil : imageContent.filename)
            return VaultStoryPage(id: id.eventID ?? id.uniqueID.value,
                                  eventID: id.eventID,
                                  source: MediaSourceProxy(source: imageContent.source, mimeType: imageContent.info?.mimetype),
                                  caption: caption?.isEmpty == false ? caption : nil,
                                  timestamp: timestamp,
                                  isHighlighted: isHighlighted)
        }
        if let videoContent {
            let caption = videoContent.caption ?? (videoContent.filename == "Storia" ? nil : videoContent.filename)
            return VaultStoryPage(id: id.eventID ?? id.uniqueID.value,
                                  eventID: id.eventID,
                                  source: MediaSourceProxy(source: videoContent.source, mimeType: videoContent.info?.mimetype),
                                  caption: caption?.isEmpty == false ? caption : nil,
                                  timestamp: timestamp,
                                  isHighlighted: isHighlighted,
                                  isVideo: true,
                                  duration: videoContent.info?.duration)
        }
        return nil
    }
}

private extension Result {
    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}
