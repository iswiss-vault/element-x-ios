//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Vault — renders a run of consecutive caption-less images from the same sender as a single
/// WhatsApp-style "album" grid: a full-width hero photo on top of justified rows, with a "+N"
/// overlay on the last visible cell when the album holds more than `maxVisible` photos.
/// Mirrors the Android `ImageAlbumView`.
struct PhotoAlbumRoomTimelineView: View {
    @Environment(\.timelineContext) private var context
    let timelineItem: PhotoAlbumRoomTimelineItem

    private static let albumWidth: CGFloat = 252
    private static let gap: CGFloat = 2
    private static let maxPerRow = 3
    private static let targetRowAspectSum: CGFloat = 2.2
    private static let maxVisible = 9

    private var isOutgoing: Bool {
        timelineItem.items.first?.isOutgoing ?? false
    }

    var body: some View {
        let allItems = timelineItem.items
        let visible = Array(allItems.prefix(Self.maxVisible))
        let hiddenCount = allItems.count - visible.count

        VStack(alignment: isOutgoing ? .trailing : .leading, spacing: 2) {
            if !isOutgoing, let name = allItems.first?.sender.disambiguatedDisplayName {
                Text(name)
                    .font(.compound.bodySMSemibold)
                    .foregroundColor(.compound.textPrimary)
                    .padding(.horizontal, 4)
            }

            VStack(spacing: Self.gap) {
                grid(visible: visible, hiddenCount: hiddenCount)
            }
            .frame(width: Self.albumWidth)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            if let lastTimestamp = allItems.last?.timestamp {
                Text(lastTimestamp.formattedTime())
                    .font(.compound.bodyXS)
                    .foregroundColor(.compound.textSecondary)
                    .padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: isOutgoing ? .trailing : .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func grid(visible: [ImageRoomTimelineItem], hiddenCount: Int) -> some View {
        let lastVisible = visible.last

        switch visible.count {
        case 0:
            EmptyView()
        case 1:
            cell(visible[0], width: Self.albumWidth, height: heroHeight(visible[0], minFactor: 0.5), extraCount: 0)
        case 2:
            albumRow(visible, lastVisible: lastVisible, hiddenCount: hiddenCount)
        default:
            // Hero photo on top, full width.
            let hero = visible[0]
            cell(hero, width: Self.albumWidth, height: heroHeight(hero, minFactor: 0.55), extraCount: 0)
            // Remaining photos packed into justified rows below.
            let rows = packRows(Array(visible.dropFirst()))
            ForEach(Array(rows.enumerated()), id: \.offset) { _, rowItems in
                albumRow(rowItems, lastVisible: lastVisible, hiddenCount: hiddenCount)
            }
        }
    }

    private func albumRow(_ items: [ImageRoomTimelineItem], lastVisible: ImageRoomTimelineItem?, hiddenCount: Int) -> some View {
        let sumAspect = items.reduce(CGFloat.zero) { $0 + aspectRatio($1) }
        let availableWidth = Self.albumWidth - Self.gap * CGFloat(items.count - 1)
        let rowHeight = min(sumAspect > 0 ? availableWidth / sumAspect : Self.albumWidth, Self.albumWidth)

        return HStack(spacing: Self.gap) {
            ForEach(items, id: \.id.uniqueID.value) { item in
                cell(item,
                     width: aspectRatio(item) * rowHeight,
                     height: rowHeight,
                     extraCount: item.id == lastVisible?.id ? hiddenCount : 0)
            }
        }
        .frame(height: rowHeight)
    }

    @ViewBuilder
    private func cell(_ item: ImageRoomTimelineItem, width: CGFloat, height: CGFloat, extraCount: Int) -> some View {
        Color.clear
            .frame(width: width, height: height)
            .overlay {
                LoadableImage(mediaSource: item.content.thumbnailInfo?.source ?? item.content.imageInfo.source,
                              mediaType: .timelineItem(uniqueID: item.id.uniqueID),
                              blurhash: item.content.blurhash,
                              size: item.content.thumbnailInfo?.size ?? item.content.imageInfo.size,
                              mediaProvider: context?.mediaProvider) {
                    placeholder(for: item)
                }
                .mediaGalleryTimelineAspectRatio(imageInfo: item.content.thumbnailInfo ?? item.content.imageInfo)
            }
            .clipped()
            .overlay {
                if extraCount > 0 {
                    ZStack {
                        Color.black.opacity(0.45)
                        Text("+\(extraCount)")
                            .font(.compound.headingMDBold)
                            .foregroundColor(.white)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.commonImage)
            .mediaPreviewTransitionSource(itemID: item.id)
            .onTapGesture {
                context?.send(viewAction: .mediaTapped(itemID: item.id))
            }
    }

    private func placeholder(for item: ImageRoomTimelineItem) -> some View {
        Rectangle()
            .foregroundColor(item.isOutgoing ? .compound._bgBubbleOutgoing : .compound._bgBubbleIncoming)
            .opacity(0.3)
    }

    /// Clamped aspect ratio (width / height) so a single very tall or very wide photo doesn't blow up a row.
    private func aspectRatio(_ item: ImageRoomTimelineItem) -> CGFloat {
        let info = item.content.thumbnailInfo ?? item.content.imageInfo
        let ratio = info.aspectRatio ?? 1
        return min(max(ratio, 0.6), 1.8)
    }

    private func heroHeight(_ item: ImageRoomTimelineItem, minFactor: CGFloat) -> CGFloat {
        let height = Self.albumWidth / aspectRatio(item)
        return min(max(height, Self.albumWidth * minFactor), Self.albumWidth)
    }

    /// Greedily pack photos into justified rows: a row closes when it reaches `maxPerRow` cells or
    /// the combined aspect ratio reaches `targetRowAspectSum` (so it doesn't get too short).
    private func packRows(_ items: [ImageRoomTimelineItem]) -> [[ImageRoomTimelineItem]] {
        var rows = [[ImageRoomTimelineItem]]()
        var current = [ImageRoomTimelineItem]()
        var sumAspect: CGFloat = 0

        for item in items {
            current.append(item)
            sumAspect += aspectRatio(item)
            if current.count >= Self.maxPerRow || sumAspect >= Self.targetRowAspectSum {
                rows.append(current)
                current = []
                sumAspect = 0
            }
        }
        if !current.isEmpty {
            rows.append(current)
        }

        return rows
    }
}
