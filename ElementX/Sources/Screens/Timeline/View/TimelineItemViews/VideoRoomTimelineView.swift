//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct VideoRoomTimelineView: View {
    @Environment(\.timelineContext) private var context
    let timelineItem: VideoRoomTimelineItem

    // Vault: view-once (ephemeral) media — the caption carries the invisible sentinel.
    // Mirrors ImageRoomTimelineView.
    @State private var viewOnceOpened = false

    private var isViewOnce: Bool {
        viewOnceKey != nil && ViewOnceMarker.isMarked(timelineItem.content.caption)
    }

    private var viewOnceKey: String? {
        timelineItem.id.eventID
    }

    private var hasMediaCaption: Bool {
        timelineItem.content.caption != nil
    }

    var body: some View {
        if isViewOnce {
            viewOnceBody
        } else {
            standardBody
        }
    }

    private var standardBody: some View {
        TimelineStyler(timelineItem: timelineItem) {
            VStack(alignment: .leading, spacing: 4) {
                thumbnail
                    .timelineMediaFrame(imageInfo: timelineItem.content.thumbnailInfo)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L10n.commonVideo)
                    // This clip shape is distinct from the one in the styler as that one
                    // operates on the entire message so wouldn't round the bottom corners.
                    .clipShape(RoundedRectangle(cornerRadius: hasMediaCaption ? 6 : 0))
                    .mediaPreviewTransitionSource(itemID: timelineItem.id)
                    .onTapGesture {
                        context?.send(viewAction: .mediaTapped(itemID: timelineItem.id))
                    }

                if let attributedCaption = timelineItem.content.formattedCaption {
                    FormattedBodyText(attributedString: attributedCaption,
                                      trailingReservedSize: timelineItem.trailingReservedSize,
                                      boostFontSize: timelineItem.shouldBoost)
                } else if let caption = timelineItem.content.caption {
                    FormattedBodyText(text: caption,
                                      trailingReservedSize: timelineItem.trailingReservedSize,
                                      boostFontSize: timelineItem.shouldBoost)
                }
            }
        }
    }

    // MARK: - View once

    private var viewOnceBody: some View {
        TimelineStyler(timelineItem: timelineItem) {
            VStack(alignment: .leading, spacing: 4) {
                viewOncePlaceholder
                if let caption = ViewOnceMarker.strip(timelineItem.content.caption) {
                    FormattedBodyText(text: caption,
                                      trailingReservedSize: timelineItem.trailingReservedSize,
                                      boostFontSize: timelineItem.shouldBoost)
                }
            }
        }
        .onAppear { viewOnceOpened = viewOnceKey.map { ViewOnceStore.shared.isOpened($0) } ?? false }
        .onReceive(ViewOnceStore.shared.openedEventIDs) { openedIDs in
            viewOnceOpened = viewOnceKey.map { openedIDs.contains($0) } ?? false
        }
    }

    private var placeholderText: String {
        if timelineItem.isOutgoing {
            return L10n.tr("Localizable", "timeline_view_once_placeholder_video")
        }
        return viewOnceOpened ? L10n.tr("Localizable", "timeline_view_once_viewed_video") : L10n.tr("Localizable", "timeline_view_once_open")
    }

    private var viewOncePlaceholder: some View {
        Button {
            // The sender must not consume (and redact) their own view-once media.
            guard !viewOnceOpened, !timelineItem.isOutgoing, let key = viewOnceKey else { return }
            ViewOnceStore.shared.markAsOpened(key)
            context?.send(viewAction: .markViewOnceOpened(itemID: timelineItem.id))
            context?.send(viewAction: .mediaTapped(itemID: timelineItem.id))
        } label: {
            VStack(spacing: 8) {
                CompoundIcon(\.visibilityOff, size: .medium, relativeTo: .compound.bodyLG)
                Text(placeholderText)
                    .font(.compound.bodySM)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.compound.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 160)
            .background(.compound.bgSubtleSecondary)
            .clipShape(RoundedRectangle(cornerRadius: hasMediaCaption ? 6 : 0))
        }
        .buttonStyle(.plain)
        .disabled(viewOnceOpened || timelineItem.isOutgoing)
        .accessibilityLabel(L10n.tr("Localizable", "timeline_view_once_placeholder_video"))
    }

    @ViewBuilder
    var thumbnail: some View {
        if let thumbnailSource = timelineItem.content.thumbnailInfo?.source {
            LoadableImage(mediaSource: thumbnailSource,
                          mediaType: .timelineItem(uniqueID: timelineItem.id.uniqueID),
                          blurhash: timelineItem.content.blurhash,
                          size: timelineItem.content.thumbnailInfo?.size,
                          mediaProvider: context?.mediaProvider) { imageView in
                imageView
                    .overlay { playIcon }
            } placeholder: {
                placeholder
            }
        } else {
            playIcon
        }
    }
    
    var playIcon: some View {
        CompoundIcon(\.playSolid, size: .medium, relativeTo: .compound.headingLG)
            .foregroundStyle(.compound.iconPrimary)
            .padding(13)
            .background {
                ZStack {
                    Circle().fill(.compound.bgSubtleSecondary)
                    Circle().stroke(.compound.borderInteractiveSecondary)
                }
            }
    }
    
    var placeholder: some View {
        Rectangle()
            .foregroundStyle(timelineItem.isOutgoing ? .compound._bgBubbleOutgoing : .compound._bgBubbleIncoming)
            .opacity(0.3)
    }
}

struct VideoRoomTimelineView_Previews: PreviewProvider, TestablePreview {
    static let viewModel = TimelineViewModel.mock
    
    static var previews: some View {
        ScrollView {
            VStack(spacing: 20.0) {
                VideoRoomTimelineView(timelineItem: makeTimelineItem())
                VideoRoomTimelineView(timelineItem: makeTimelineItem(isEdited: true))
                
                // Blurhash item?
                
                VideoRoomTimelineView(timelineItem: makeTimelineItem(caption: "This is a great video 😎"))
                VideoRoomTimelineView(timelineItem: makeTimelineItem(caption: "This is a great video with a really long multiline caption",
                                                                     isEdited: true))
            }
        }
        .environmentObject(viewModel.context)
        .environment(\.timelineContext, viewModel.context)
        .previewLayout(.fixed(width: 390, height: 975))
        .padding(.bottom, 20)
    }
    
    private static func makeTimelineItem(caption: String? = nil, isEdited: Bool = false) -> VideoRoomTimelineItem {
        VideoRoomTimelineItem(id: .randomEvent,
                              timestamp: .mock,
                              isOutgoing: false,
                              isEditable: false,
                              canBeRepliedTo: true,
                              sender: .init(id: "Bob"),
                              content: .init(filename: "video.mp4",
                                             caption: caption,
                                             videoInfo: .mockVideo,
                                             thumbnailInfo: .mockVideoThumbnail,
                                             blurhash: "L%KUc%kqS$RP?Ks,WEf8OlrqaekW"),
                              properties: .init(isEdited: isEdited))
    }
}
