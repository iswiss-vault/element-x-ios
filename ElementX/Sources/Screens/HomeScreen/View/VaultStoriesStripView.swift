//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Compound
import PhotosUI
import SwiftUI

/// Media waiting in the caption composer before being published as a story.
struct VaultPendingStoryMedia: Identifiable {
    enum Kind {
        case image(Data)
        case video(URL, duration: TimeInterval, mimeType: String)
    }

    let id = UUID()
    let kind: Kind

    /// Deletes the temporary video file when the user abandons the composer.
    func cleanUp() {
        if case let .video(url, _, _) = kind {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

/// Gallery videos are imported as a temporary file copy (loading them as Data would
/// balloon memory on longer clips).
struct VaultStoryVideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("vault-story-\(UUID().uuidString).\(received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return Self(url: copy)
        }
    }
}

/// Vault — Telegram-style stories strip shown above the chat list: "La tua storia" first
/// (tap = view when active / add when not), then contacts with active stories
/// (gold ring = unseen, grey = seen). Parity with the Android fork.
struct VaultStoriesStripView: View {
    @ObservedObject var context: HomeScreenViewModel.Context

    @State private var photosPickerItem: PhotosPickerItem?
    @State private var showPhotosPicker = false
    @State private var showCamera = false
    @State private var pendingMedia: VaultPendingStoryMedia?
    @State private var showVideoTooLongAlert = false
    @State private var viewingMine = false
    @State private var viewingContact: VaultContactStory?

    /// The longest video accepted from the gallery, matching the recording cap plus headroom.
    static let maxVideoDuration: TimeInterval = 60

    private var snapshot: VaultStoriesSnapshot { context.viewState.vaultStories }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                myStoryItem
                ForEach(snapshot.contacts) { contact in
                    contactItem(contact)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .task { context.send(viewAction: .vaultStoriesRefresh) }
        .photosPicker(isPresented: $showPhotosPicker, selection: $photosPickerItem, matching: .any(of: [.images, .videos]))
        .onChange(of: photosPickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let movieType = newItem.supportedContentTypes.first(where: { $0.conforms(to: .movie) }) {
                    if let received = try? await newItem.loadTransferable(type: VaultStoryVideoFile.self) {
                        let duration = (try? await AVURLAsset(url: received.url).load(.duration).seconds) ?? 0
                        if duration > Self.maxVideoDuration {
                            try? FileManager.default.removeItem(at: received.url)
                            showVideoTooLongAlert = true
                        } else {
                            pendingMedia = VaultPendingStoryMedia(kind: .video(received.url,
                                                                               duration: duration,
                                                                               mimeType: movieType.preferredMIMEType ?? "video/mp4"))
                        }
                    }
                } else if let data = try? await newItem.loadTransferable(type: Data.self) {
                    pendingMedia = VaultPendingStoryMedia(kind: .image(data))
                }
                photosPickerItem = nil
            }
        }
        .alert("Video troppo lungo", isPresented: $showVideoTooLongAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Puoi pubblicare video fino a \(Int(Self.maxVideoDuration)) secondi.")
        }
        .fullScreenCover(isPresented: $viewingMine) {
            VaultStoryViewer(authorName: context.viewState.userDisplayName ?? context.viewState.userID,
                             authorAvatarURL: context.viewState.userAvatarURL,
                             authorID: context.viewState.userID,
                             pages: snapshot.myPages,
                             allowsEngagement: false,
                             context: context)
        }
        .fullScreenCover(item: $viewingContact) { contact in
            VaultStoryViewer(authorName: contact.authorName ?? contact.authorID,
                             authorAvatarURL: contact.authorAvatarURL,
                             authorID: contact.authorID,
                             pages: contact.pages,
                             allowsEngagement: true,
                             storyRoomID: contact.roomID,
                             context: context)
        }
        .fullScreenCover(isPresented: $showCamera) {
            VaultStoryCameraView { kind in
                showCamera = false
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    pendingMedia = VaultPendingStoryMedia(kind: kind)
                }
            } onPickFromGallery: {
                showCamera = false
                // Wait for the camera cover to finish dismissing: presenting the picker
                // while the dismissal is still animating silently drops it.
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    showPhotosPicker = true
                }
            } onCancel: {
                showCamera = false
            }
        }
        .fullScreenCover(item: $pendingMedia) { media in
            VaultStoryCaptionComposer(media: media) { caption in
                switch media.kind {
                case .image(let data):
                    context.send(viewAction: .vaultPostStory(imageData: data, mimeType: "image/jpeg", caption: caption))
                case .video(let url, let duration, let mimeType):
                    context.send(viewAction: .vaultPostVideoStory(fileURL: url, mimeType: mimeType, duration: duration, caption: caption))
                }
                pendingMedia = nil
            } onCancel: {
                media.cleanUp()
                pendingMedia = nil
            }
        }
    }

    private var myStoryItem: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                LoadableAvatarImage(url: context.viewState.userAvatarURL,
                                    name: context.viewState.userDisplayName,
                                    contentID: context.viewState.userID,
                                    avatarSize: .custom(60),
                                    mediaProvider: context.mediaProvider)
                    .clipShape(.circle)
                    .overlay {
                        // The ring lives on a larger frame so it circles the photo from OUTSIDE
                        // with a small gap (Android's ringGap) and never breathes over the image.
                        if context.viewState.vaultStoryUploading {
                            VaultStoryUploadingRing()
                                .frame(width: 60 + VaultStoryRing.frameOutset, height: 60 + VaultStoryRing.frameOutset)
                        } else if !snapshot.myPages.isEmpty {
                            VaultStoryRing(seen: false)
                                .frame(width: 60 + VaultStoryRing.frameOutset, height: 60 + VaultStoryRing.frameOutset)
                        }
                    }
                if !context.viewState.vaultStoryUploading {
                    // Always visible: with an active story the avatar tap opens the viewer,
                    // so the + badge is the camera's only discoverable entry point.
                    Circle()
                        .fill(VaultStoryRing.gold)
                        .frame(width: 22, height: 22)
                        .overlay {
                            Image(systemName: snapshot.myPages.isEmpty ? "plus" : "camera.fill")
                                .font(.system(size: snapshot.myPages.isEmpty ? 12 : 10, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .overlay {
                            Circle().strokeBorder(.background, lineWidth: 1.5)
                        }
                        .onTapGesture { showCamera = true }
                }
            }
            Text(context.viewState.vaultStoryUploading ? "Caricamento…" : "La tua storia")
                .font(.compound.bodySM)
                .foregroundStyle(.compound.textSecondary)
                .lineLimit(1)
        }
        .frame(width: 76)
        .onTapGesture {
            if snapshot.myPages.isEmpty {
                showCamera = true
            } else {
                viewingMine = true
            }
        }
        .onLongPressGesture {
            showCamera = true
        }
    }

    private func contactItem(_ contact: VaultContactStory) -> some View {
        VStack(spacing: 8) {
            LoadableAvatarImage(url: contact.authorAvatarURL,
                                name: contact.authorName,
                                contentID: contact.authorID,
                                avatarSize: .custom(60),
                                mediaProvider: context.mediaProvider)
                .clipShape(.circle)
                .overlay {
                    VaultStoryRing(seen: contact.seen)
                        .frame(width: 60 + VaultStoryRing.frameOutset, height: 60 + VaultStoryRing.frameOutset)
                }
            Text(contact.authorName ?? contact.authorID)
                .font(.compound.bodySM)
                .foregroundStyle(.compound.textSecondary)
                .lineLimit(1)
        }
        .frame(width: 76)
        .onTapGesture { viewingContact = contact }
    }
}

/// The gold→bordeaux story ring; a thin static grey ring once seen — the missing pulse IS the
/// "already watched" signal, Instagram-style. The ring sits OUTSIDE the photo with a small gap
/// (give it a frame larger than the avatar) and breathes inside that gap, never over the image.
struct VaultStoryRing: View {
    static let gold = Color(red: 0.773, green: 0.647, blue: 0.447) // #C5A572
    static let bordeaux = Color(red: 0.620, green: 0.169, blue: 0.227) // #9E2B3A
    /// How much wider than the avatar the ring's frame must be for the gap + breathing room.
    static let frameOutset: CGFloat = 12

    let seen: Bool
    @State private var pulse = false

    var body: some View {
        Circle()
            .strokeBorder(seen ? AnyShapeStyle(Color.gray.opacity(0.45)) :
                AnyShapeStyle(AngularGradient(colors: [Self.gold, Self.bordeaux, Self.gold], center: .center)),
                lineWidth: seen ? 1.5 : 3)
            .scaleEffect(seen ? 1 : (pulse ? 1 : 0.94))
            .opacity(seen ? 1 : (pulse ? 1 : 0.75))
            .animation(seen ? nil : .easeInOut(duration: 0.85).repeatForever(autoreverses: true), value: pulse)
            .onAppear { if !seen { pulse = true } }
            .onChange(of: seen) { _, isSeen in
                if isSeen { pulse = false }
            }
    }
}

/// The spinning gold arc shown around your avatar while a story is uploading — instant feedback
/// that the post was taken (Instagram-style).
struct VaultStoryUploadingRing: View {
    @State private var rotate = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.8)
            .stroke(AngularGradient(colors: [VaultStoryRing.gold, VaultStoryRing.bordeaux, VaultStoryRing.gold], center: .center),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .rotationEffect(.degrees(rotate ? 360 : 0))
            .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: rotate)
            .onAppear { rotate = true }
    }
}

/// Full-screen social viewer: segmented progress, auto-advance, tap right/left to navigate,
/// swipe down to dismiss. Own story shows seen-by + replies; contact story shows ❤️ + DM reply.
struct VaultStoryViewer: View {
    let authorName: String
    let authorAvatarURL: URL?
    let authorID: String
    let pages: [VaultStoryPage]
    let allowsEngagement: Bool
    var storyRoomID: String?
    @ObservedObject var context: HomeScreenViewModel.Context

    private var comments: [VaultStoryComment] {
        if let storyRoomID {
            return context.viewState.vaultStories.contacts.first { $0.roomID == storyRoomID }?.comments ?? []
        }
        return context.viewState.vaultStories.myComments
    }

    private var seenBy: [VaultSeenBy] {
        storyRoomID == nil ? context.viewState.vaultStories.mySeenBy : []
    }

    private var reactions: [VaultReaction] {
        storyRoomID == nil ? context.viewState.vaultStories.myReactions : []
    }

    @Environment(\.dismiss) private var dismiss

    @State private var pageIndex = 0
    @State private var progress = 0.0
    @State private var image: UIImage?
    @State private var videoPlayer: AVPlayer?
    /// Keeps the SDK's temporary decrypted file alive while the video plays.
    @State private var videoHandle: MediaFileHandleProxy?
    /// Next video pages downloaded and buffered ahead, keyed by page id, so advancing to a video
    /// is an instant swap instead of a black download gap. Cleared on dismiss.
    @State private var preloadedVideos: [String: (player: AVPlayer, handle: MediaFileHandleProxy, poster: UIImage?)] = [:]
    /// The current video's first frame, shown behind the player so the swap never flashes black.
    @State private var videoPoster: UIImage?
    /// A page whose media failed to load still auto-advances on the fixed window, so a single
    /// broken page never freezes the whole sequence.
    @State private var loadFailed = false
    @State private var replyText = ""
    @State private var dragOffset: CGFloat = 0
    @State private var burstEmoji: String?
    @State private var showSeenBySheet = false
    @State private var showCommentsSheet = false

    private let timer = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()
    private var page: VaultStoryPage? { pages.indices.contains(pageIndex) ? pages[pageIndex] : nil }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if page?.isVideo == true, let videoPlayer {
                // Poster (the video's first frame) sits behind the player, which is transparent
                // until it draws its own first frame — so a page-to-page video swap never flashes
                // black while the new layer warms up.
                if let videoPoster {
                    Image(uiImage: videoPoster)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                VaultVideoPlayerView(player: videoPlayer)
                    .ignoresSafeArea()
            } else if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if loadFailed {
                VStack(spacing: 8) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 34))
                    Text("Contenuto non disponibile")
                        .font(.compound.bodyMD)
                }
                .foregroundStyle(.white.opacity(0.7))
            } else {
                ProgressView().tint(.white)
            }

            navigationTapZones
            topBar
            bottomBar

            if let burstEmoji {
                VaultEmojiRain(emoji: burstEmoji)
            }
        }
        .animation(.spring(duration: 0.35), value: burstEmoji)
        .offset(y: dragOffset)
        .gesture(dismissDragGesture)
        .task { context.send(viewAction: .vaultStoriesRefresh) }
        .task(id: page?.id) { await loadCurrentPage() }
        .onReceive(timer) { _ in advanceProgress() }
        .onDisappear {
            videoPlayer?.pause()
            preloadedVideos.values.forEach { $0.player.pause() }
            preloadedVideos.removeAll()
        }
        .statusBarHidden()
        .sheet(isPresented: $showSeenBySheet) {
            NavigationStack {
                List(seenBy) { viewer in
                    Button {
                        showSeenBySheet = false
                        dismiss()
                        context.send(viewAction: .vaultOpenDM(userID: viewer.userID))
                    } label: {
                        HStack(spacing: 12) {
                            LoadableAvatarImage(url: viewer.avatarURL, name: viewer.name, contentID: viewer.userID,
                                                avatarSize: .custom(36), mediaProvider: context.mediaProvider)
                                .clipShape(.circle)
                            Text(viewer.name).font(.compound.bodyLG).foregroundStyle(.compound.textPrimary)
                            Spacer()
                            if let reaction = viewer.reaction {
                                Text(reaction).font(.system(size: 20))
                            }
                            Image(systemName: "message").foregroundStyle(.compound.iconSecondary)
                        }
                    }
                }
                .navigationTitle("Visto da \(seenBy.count)")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showCommentsSheet) {
            // Instagram-style activity sheet: slides up over the story, drag up for full height.
            VaultStoryRepliesSheet(comments: comments, mediaProvider: context.mediaProvider)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(red: 0.10, green: 0.10, blue: 0.11))
                .presentationCornerRadius(22)
        }
    }

    /// A reply that floats over the photo: a frosted-glass pill with a gold monogram, softly shadowed.
    private func commentBubble(_ comment: VaultStoryComment) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(String(comment.authorName.prefix(1)).uppercased())
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.black.opacity(0.75))
                .frame(width: 26, height: 26)
                .background(Circle().fill(VaultStoryRing.gold))
            VStack(alignment: .leading, spacing: 1) {
                Text(comment.authorName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text(comment.text)
                    .font(.compound.bodySM)
                    .foregroundStyle(.white)
            }
        }
        .padding(.leading, 5)
        .padding(.trailing, 14)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.28), radius: 7, y: 3)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var navigationTapZones: some View {
        HStack(spacing: 0) {
            Color.clear.contentShape(.rect)
                .frame(maxWidth: .infinity)
                .onTapGesture { goPrevious() }
            Color.clear.contentShape(.rect)
                .frame(maxWidth: .infinity)
                .frame(maxWidth: .infinity)
                .onTapGesture { goNext() }
        }
    }

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(pages.indices, id: \.self) { index in
                    Capsule()
                        .fill(.white.opacity(0.3))
                        .frame(height: 3)
                        .overlay(alignment: .leading) {
                            GeometryReader { geometry in
                                Capsule()
                                    .fill(.white)
                                    .frame(width: geometry.size.width * segmentFill(for: index))
                            }
                        }
                }
            }
            HStack(spacing: 8) {
                LoadableAvatarImage(url: authorAvatarURL,
                                    name: authorName,
                                    contentID: authorID,
                                    avatarSize: .custom(32),
                                    mediaProvider: context.mediaProvider)
                    .clipShape(.circle)
                VStack(alignment: .leading, spacing: 0) {
                    Text(authorName)
                        .font(.compound.bodyMDSemibold)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let timestamp = page?.timestamp {
                        HStack(spacing: 4) {
                            if page?.isHighlighted ?? false {
                                Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(VaultStoryRing.gold)
                                Text("In evidenza").font(.compound.bodySM).foregroundStyle(VaultStoryRing.gold)
                            } else {
                                Text(timeAgo(timestamp)).font(.compound.bodySM).foregroundStyle(.white.opacity(0.7))
                            }
                        }
                    }
                }
                Spacer()
                if !allowsEngagement, let eventID = page?.eventID, let roomID = context.viewState.vaultStories.myStoriesRoomID {
                    Button {
                        context.send(viewAction: .vaultToggleHighlight(roomID: roomID, eventID: eventID))
                    } label: {
                        Image(systemName: (page?.isHighlighted ?? false) ? "star.fill" : "star")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle((page?.isHighlighted ?? false) ? VaultStoryRing.gold : .white)
                    }
                    .padding(.trailing, 4)
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .background(alignment: .top) {
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 140)
                .ignoresSafeArea(edges: .top)
        }
    }

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Spacer()
            if let caption = page?.caption {
                Text(caption)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.white)
            }
            if !comments.isEmpty {
                let recent = Array(comments.suffix(3))
                VStack(alignment: .leading, spacing: 7) {
                    if comments.count > 3 {
                        Text("Vedi tutte le \(comments.count) risposte")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    ForEach(Array(recent.enumerated()), id: \.element.id) { index, comment in
                        // Older replies float slightly more transparent, giving a soft stacked feel.
                        commentBubble(comment)
                            .opacity(0.6 + 0.4 * Double(index + 1) / Double(recent.count))
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.45, dampingFraction: 0.8), value: comments.count)
                .contentShape(.rect)
                .onTapGesture { showCommentsSheet = true }
            }
            if !allowsEngagement, !reactions.isEmpty {
                Button {
                    showSeenBySheet = true
                } label: {
                    HStack(spacing: 8) {
                        ForEach(reactions) { reaction in
                            HStack(spacing: 4) {
                                Text(reaction.emoji).font(.system(size: 16))
                                Text("\(reaction.count)").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            if !allowsEngagement {
                Button {
                    if !seenBy.isEmpty { showSeenBySheet = true }
                } label: {
                    HStack(spacing: 8) {
                        if seenBy.isEmpty {
                            Image(systemName: "eye").foregroundStyle(.white.opacity(0.8))
                            Text("Ancora nessuna visualizzazione")
                                .font(.compound.bodySM).foregroundStyle(.white)
                        } else {
                            HStack(spacing: -8) {
                                ForEach(seenBy.prefix(3)) { viewer in
                                    LoadableAvatarImage(url: viewer.avatarURL, name: viewer.name, contentID: viewer.userID,
                                                        avatarSize: .custom(24), mediaProvider: context.mediaProvider)
                                        .clipShape(.circle)
                                        .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1.5))
                                }
                            }
                            Text("Visto da \(seenBy.count)")
                                .font(.compound.bodySMSemibold).foregroundStyle(.white)
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            if allowsEngagement {
                VStack(spacing: 14) {
                    if replyText.isEmpty {
                        HStack(spacing: 0) {
                            ForEach(["❤️", "😂", "😮", "🔥", "👏", "😢"], id: \.self) { emoji in
                                Button {
                                    sendReaction(emoji)
                                } label: {
                                    Text(emoji)
                                        .font(.system(size: 32))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    HStack(spacing: 10) {
                        TextField("", text: $replyText,
                                  prompt: Text("Rispondi a \(authorName)…").foregroundStyle(.white.opacity(0.6)))
                            .foregroundStyle(.white)
                            .tint(VaultStoryRing.gold)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .background(Capsule().fill(.black.opacity(0.35)))
                            .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                        if !replyText.isEmpty {
                            Button {
                                if let storyRoomID {
                                    context.send(viewAction: .vaultReplyToStory(roomID: storyRoomID, text: replyText))
                                }
                                replyText = ""
                                burstEmoji = "📨"
                                Task {
                                    try? await Task.sleep(for: .seconds(1.3))
                                    burstEmoji = nil
                                }
                            } label: {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44)
                                    .background(Circle().fill(VaultStoryRing.gold))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
        .background(alignment: .bottom) {
            // Keep the scrim only as tall as the content needs, so an own story with just the
            // "seen by" line doesn't get a heavy dark band across the bottom.
            LinearGradient(colors: [.clear, .black.opacity(0.4), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                .frame(height: allowsEngagement ? 240 : (comments.isEmpty ? 120 : 190))
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private var dismissDragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                dragOffset = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > 150 {
                    dismiss()
                } else {
                    dragOffset = 0
                }
            }
    }

    private func segmentFill(for index: Int) -> Double {
        if index < pageIndex { return 1 }
        if index == pageIndex { return progress }
        return 0
    }

    private func advanceProgress() {
        // Pause while replying, while a reaction burst is on screen, or while the user is reading
        // the "seen by" / replies sheet — so the story doesn't advance out from under the stats.
        guard replyText.isEmpty, burstEmoji == nil, !showSeenBySheet, !showCommentsSheet else {
            videoPlayer?.pause()
            return
        }
        // A media that failed to load (or a video whose duration never becomes known) advances on
        // the fixed window like a photo, so the viewer can never get stuck on a dead page.
        if page?.isVideo == true, !loadFailed,
           let videoPlayer, let item = videoPlayer.currentItem, item.duration.seconds.isFinite {
            if videoPlayer.rate == 0, item.status == .readyToPlay, progress < 1 {
                videoPlayer.play()
            }
            let elapsed = videoPlayer.currentTime().seconds
            if elapsed.isFinite {
                progress = min(1, elapsed / max(0.1, item.duration.seconds))
            }
            if progress >= 0.999 { goNext() }
        } else {
            // Photo pages (and any page whose media load failed) advance on the fixed window.
            // A video still legitimately loading has image == nil and loadFailed == false, so it
            // waits here rather than skipping.
            guard image != nil || loadFailed else { return }
            progress += 0.05 / 6.0
            if progress >= 1 { goNext() }
        }
    }

    private func goNext() {
        if pageIndex < pages.count - 1 {
            pageIndex += 1
            progress = 0
        } else if allowsEngagement {
            // Contact stories close when they finish; your own story instead holds on the last
            // page so you can read who saw it and the reactions at your own pace (close with X).
            dismiss()
        } else {
            progress = 1
            videoPlayer?.pause()
        }
    }

    private func sendReaction(_ emoji: String) {
        guard let eventID = page?.eventID, let storyRoomID else { return }
        context.send(viewAction: .vaultReactToStory(roomID: storyRoomID, eventID: eventID, emoji: emoji))
        burstEmoji = emoji
        Task {
            try? await Task.sleep(for: .seconds(1.3))
            burstEmoji = nil
        }
    }

    private func goPrevious() {
        guard pageIndex > 0 else { return }
        pageIndex -= 1
        progress = 0
    }

    private func loadCurrentPage() async {
        guard let page else { return }
        image = nil
        loadFailed = false
        videoPoster = nil
        videoPlayer?.pause()
        videoPlayer = nil
        videoHandle = nil
        if allowsEngagement, let storyRoomID, let eventID = page.eventID {
            context.send(viewAction: .vaultMarkStorySeen(roomID: storyRoomID, eventID: eventID, timestamp: page.timestamp))
        }
        if page.isVideo {
            if let preloaded = preloadedVideos.removeValue(forKey: page.id) {
                // Already downloaded and buffered while the previous page played — instant swap,
                // with its first frame shown immediately so nothing flashes black.
                videoPoster = preloaded.poster
                videoHandle = preloaded.handle
                videoPlayer = preloaded.player
                // Preloaded player was created but never played, so it's already at the start.
                preloaded.player.play()
            } else if case let .success(handle) = await context.mediaProvider?.loadFileFromSource(page.source, filename: "storia.mp4") ?? .failure(.failedRetrievingFile),
                      let url = handle.url {
                videoHandle = handle
                videoPoster = await posterFrame(from: url)
                let player = AVPlayer(url: url)
                videoPlayer = player
                player.play()
            } else {
                // Download/decrypt failed — don't strand the viewer on this page.
                loadFailed = true
            }
        } else if case let .success(loaded) = await context.mediaProvider?.loadImageFromSource(page.source, size: nil) ?? .failure(.failedRetrievingImage) {
            image = loaded
        } else {
            loadFailed = true
        }
        // Buffer the next video (if any) so the upcoming transition has no black gap.
        Task { await preloadNextVideo() }
    }

    /// Downloads and buffers the next page's video ahead of time, without blocking the current one.
    private func preloadNextVideo() async {
        let nextIndex = pageIndex + 1
        guard pages.indices.contains(nextIndex) else { return }
        let next = pages[nextIndex]
        guard next.isVideo, preloadedVideos[next.id] == nil else { return }
        if case let .success(handle) = await context.mediaProvider?.loadFileFromSource(next.source, filename: "storia.mp4") ?? .failure(.failedRetrievingFile),
           let url = handle.url {
            let poster = await posterFrame(from: url)
            // Create the player so it starts buffering; leave it paused until we switch to it.
            let player = AVPlayer(url: url)
            player.pause()
            preloadedVideos[next.id] = (player, handle, poster)
        }
    }

    /// The first frame of a local video, shown behind the player during a swap so it never flashes black.
    private func posterFrame(from url: URL) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        return await withCheckedContinuation { continuation in
            generator.generateCGImageAsynchronously(for: .zero) { cgImage, _, _ in
                continuation.resume(returning: cgImage.map { UIImage(cgImage: $0) })
            }
        }
    }

    private func timeAgo(_ date: Date) -> String {
        let minutes = max(0, Int(-date.timeIntervalSinceNow / 60))
        if minutes < 1 { return "adesso" }
        if minutes < 60 { return "\(minutes) min fa" }
        return "\(minutes / 60) h fa"
    }
}

/// Preview + optional caption before publishing.
struct VaultStoryCaptionComposer: View {
    let media: VaultPendingStoryMedia
    let onPublish: (String?) -> Void
    let onCancel: () -> Void

    @State private var caption = ""
    @State private var previewPlayer: AVQueuePlayer?
    @State private var previewLooper: AVPlayerLooper?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch media.kind {
            case .image(let imageData):
                if let image = UIImage(data: imageData) {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case .video(let url, _, _):
                VaultVideoPlayerView(player: previewPlayer ?? AVQueuePlayer())
                    .ignoresSafeArea()
                    .onAppear {
                        let item = AVPlayerItem(url: url)
                        let player = AVQueuePlayer()
                        previewLooper = AVPlayerLooper(player: player, templateItem: item)
                        player.isMuted = false
                        player.play()
                        previewPlayer = player
                    }
                    .onDisappear {
                        previewPlayer?.pause()
                        previewLooper = nil
                        previewPlayer = nil
                    }
            }

            VStack {
                HStack {
                    Button { onCancel() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(.black.opacity(0.35)))
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                Spacer()
                VStack(spacing: 10) {
                    TextField("Aggiungi una didascalia…", text: $caption)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        onPublish(caption.isEmpty ? nil : caption)
                    } label: {
                        Text("Pubblica storia")
                            .font(.compound.bodyLGSemibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(VaultStoryRing.bordeaux)
                }
                .padding()
                .background {
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
        }
        .statusBarHidden()
    }
}

/// Instagram-style replies sheet: dark panel sliding over the story, avatar + name + time + text rows.
struct VaultStoryRepliesSheet: View {
    let comments: [VaultStoryComment]
    let mediaProvider: MediaProviderProtocol?

    var body: some View {
        VStack(spacing: 0) {
            Text("Risposte")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.top, 16)
                .padding(.bottom, 12)
            Divider().overlay(.white.opacity(0.12))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(comments.reversed()) { comment in
                        HStack(alignment: .top, spacing: 12) {
                            LoadableAvatarImage(url: comment.avatarURL,
                                                name: comment.authorName,
                                                contentID: comment.authorID,
                                                avatarSize: .custom(38),
                                                mediaProvider: mediaProvider)
                                .clipShape(.circle)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(comment.authorName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.white)
                                    Text(shortTimeAgo(comment.timestamp))
                                        .font(.system(size: 13))
                                        .foregroundStyle(.white.opacity(0.5))
                                }
                                Text(comment.text)
                                    .font(.system(size: 14))
                                    .foregroundStyle(.white.opacity(0.95))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
        }
    }

    private func shortTimeAgo(_ date: Date) -> String {
        let minutes = max(0, Int(-date.timeIntervalSinceNow) / 60)
        if minutes < 1 { return "adesso" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) h" }
        return "\(hours / 24) g"
    }
}

/// Bare AVPlayerLayer host (no system controls) for story video playback.
struct VaultVideoPlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> VaultPlayerLayerView {
        let view = VaultPlayerLayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        // Display-only: without this the full-screen player view swallows touches meant for the
        // controls layered above it (e.g. the composer's cancel X and the viewer's tap zones).
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: VaultPlayerLayerView, context: Context) {
        uiView.playerLayer.player = player
    }
}

final class VaultPlayerLayerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    // swiftlint:disable:next force_cast
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Instagram-style feedback for a story reaction: copies of the emoji float up over the photo.
struct VaultEmojiRain: View {
    let emoji: String
    @State private var animate = false

    private let seeds: [(x: CGFloat, delay: Double, size: CGFloat)] = [
        (-90, 0, 34), (-30, 0.10, 46), (40, 0.18, 38), (90, 0.06, 30), (0, 0.24, 54), (65, 0.30, 40)
    ]

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(0..<seeds.count, id: \.self) { index in
                    let seed = seeds[index]
                    Text(emoji)
                        .font(.system(size: seed.size))
                        .position(x: geometry.size.width / 2 + seed.x,
                                  y: animate ? geometry.size.height * 0.18 : geometry.size.height * 0.72)
                        .opacity(animate ? 0 : 1)
                        .animation(.easeOut(duration: 1.1).delay(seed.delay), value: animate)
                }
            }
        }
        .allowsHitTesting(false)
        .onAppear { animate = true }
    }
}
