//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Vault: tracks the window-space frames of the media thumbnails currently visible in a timeline
/// so the QuickLook preview can zoom from (and back to) the tapped thumbnail, WhatsApp-style,
/// instead of animating from a placeholder at the bottom of the screen.
///
/// The timeline media views keep their frame up to date while visible; the preview's hosting
/// controller looks the frame up by the previewed item's ID when QuickLook asks for a
/// transition view.
@MainActor
enum MediaPreviewTransitionSource {
    private static var frames: [TimelineItemIdentifier.EventOrTransactionID: CGRect] = [:]

    static func update(_ frame: CGRect, for id: TimelineItemIdentifier.EventOrTransactionID) {
        frames[id] = frame
    }

    static func frame(for id: TimelineItemIdentifier.EventOrTransactionID) -> CGRect? {
        frames[id]
    }
}

extension View {
    /// Marks this view as the visual source of the media preview zoom transition for the given
    /// timeline item: while visible, its window-space frame is kept available for the QuickLook
    /// presentation and dismissal animations. Apply it to the tappable thumbnail.
    func mediaPreviewTransitionSource(itemID: TimelineItemIdentifier) -> some View {
        modifier(MediaPreviewTransitionSourceModifier(itemID: itemID))
    }
}

private struct MediaPreviewTransitionSourceModifier: ViewModifier {
    let itemID: TimelineItemIdentifier

    @ViewBuilder
    func body(content: Content) -> some View {
        if let id = itemID.eventOrTransactionID {
            // The frame is intentionally kept after the view disappears: presenting the preview
            // full screen unmounts the timeline underneath, and the dismissal animation still
            // needs the thumbnail's last known position to zoom back towards it.
            content
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { newValue in
                    MediaPreviewTransitionSource.update(newValue, for: id)
                }
        } else {
            content
        }
    }
}
