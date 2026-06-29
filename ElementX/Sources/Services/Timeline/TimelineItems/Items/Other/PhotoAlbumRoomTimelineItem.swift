//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Vault — a run of consecutive caption-less images from the same sender, rendered as a
/// single "album" grid bubble (mirrors the Android `ImageAlbumView`). Each image remains a
/// real timeline event, so tapping a cell opens that specific image in the media preview.
nonisolated struct PhotoAlbumRoomTimelineItem: RoomTimelineItemProtocol, Equatable {
    let id: TimelineItemIdentifier
    let items: [ImageRoomTimelineItem]

    init(items: [ImageRoomTimelineItem]) {
        guard let firstItem = items.first else {
            fatalError("A photo album must contain at least one image.")
        }

        self.items = items
        id = firstItem.id
    }
}

extension ImageRoomTimelineItem {
    /// Whether this image can be folded into a photo "album" grid. Captioned images, replies,
    /// reacted images and failed sends are kept standalone so their extra UI (caption, reactions,
    /// reply context, send status) isn't lost inside the grid.
    var isAlbumGroupable: Bool {
        content.caption == nil
            && content.formattedCaption == nil
            && properties.replyDetails == nil
            && properties.reactions.isEmpty
            && !hasFailedToSend
    }
}
