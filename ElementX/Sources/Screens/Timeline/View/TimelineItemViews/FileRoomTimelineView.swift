//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct FileRoomTimelineView: View {
    @Environment(\.timelineContext) private var context
    let timelineItem: FileRoomTimelineItem

    // Vault: view-once (ephemeral) document — the caption carries the invisible sentinel.
    @State private var viewOnceOpened = false

    // Vault: a sealed document is recognised by its mime type or .vault extension.
    private var isSealed: Bool {
        SealedDocument.isSealed(mimeType: timelineItem.content.contentType?.preferredMIMEType,
                                fileExtension: (timelineItem.content.filename as NSString).pathExtension)
    }

    private var viewOnceKey: String? {
        timelineItem.id.eventID
    }

    private var isViewOnce: Bool {
        viewOnceKey != nil && ViewOnceMarker.isMarked(timelineItem.content.caption)
    }

    var body: some View {
        if isViewOnce {
            viewOnceBody
        } else if isSealed {
            SealedDocumentRoomTimelineView(timelineItem: timelineItem)
        } else {
            standardBody
        }
    }

    private var standardBody: some View {
        TimelineStyler(timelineItem: timelineItem) {
            MediaFileRoomTimelineContent(filename: timelineItem.content.filename,
                                         fileSize: timelineItem.content.fileSize,
                                         caption: timelineItem.content.caption,
                                         formattedCaption: timelineItem.content.formattedCaption,
                                         trailingReservedSize: timelineItem.trailingReservedSize,
                                         shouldBoost: timelineItem.shouldBoost) {
                context?.send(viewAction: .mediaTapped(itemID: timelineItem.id))
            }
            .accessibilityLabel(L10n.commonFile)
        }
    }

    // MARK: - View once

    private var fileViewOncePlaceholderText: String {
        if timelineItem.isOutgoing {
            return L10n.tr("Localizable", "timeline_view_once_placeholder")
        }
        return viewOnceOpened ? L10n.tr("Localizable", "timeline_view_once_viewed") : L10n.tr("Localizable", "timeline_view_once_open")
    }

    private var viewOnceBody: some View {
        TimelineStyler(timelineItem: timelineItem) {
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    // The sender must not consume (and redact) their own view-once document.
                    guard !viewOnceOpened, !timelineItem.isOutgoing, let key = viewOnceKey else { return }
                    ViewOnceStore.shared.markAsOpened(key)
                    context?.send(viewAction: .markViewOnceOpened(itemID: timelineItem.id))
                    context?.send(viewAction: .mediaTapped(itemID: timelineItem.id))
                } label: {
                    HStack(spacing: 8) {
                        CompoundIcon(\.visibilityOff, size: .medium, relativeTo: .compound.bodyLG)
                        Text(fileViewOncePlaceholderText)
                            .font(.compound.bodyMD)
                    }
                    .foregroundStyle(.compound.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .disabled(viewOnceOpened || timelineItem.isOutgoing)
                .accessibilityLabel(L10n.tr("Localizable", "timeline_view_once_placeholder"))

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
}

// MARK: Content

struct MediaFileRoomTimelineContent: View {
    let filename: String
    let fileSize: UInt?
    let caption: String?
    let formattedCaption: AttributedString?
    var trailingReservedSize: CGSize = .zero
    var shouldBoost = false
    var isAudioFile = false
    
    private var fileDescription: String {
        var fileDescription = "\(filename.validatedFileExtension.uppercased())"
        if let fileSize {
            fileDescription += " (\(fileSize.formatted(.byteCount(style: .file))))"
        }
        return fileDescription
    }
    
    var onMediaTap: (() -> Void)?
    
    private var icon: KeyPath<CompoundIcons, Image> {
        isAudioFile ? \.audio : \.attachment
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let onMediaTap {
                filePreview
                    .onTapGesture {
                        onMediaTap()
                    }
            } else {
                filePreview
            }
            
            if let formattedCaption {
                FormattedBodyText(attributedString: formattedCaption,
                                  trailingReservedSize: trailingReservedSize,
                                  boostFontSize: shouldBoost)
            } else if let caption {
                FormattedBodyText(text: caption,
                                  trailingReservedSize: trailingReservedSize,
                                  boostFontSize: shouldBoost)
            }
        }
    }
    
    var filePreview: some View {
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(filename)
                    .foregroundStyle(.compound.textPrimary)
                    .font(.compound.bodyLG)
                Text(fileDescription)
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }
            .font(.compound.bodyLG)
            .foregroundStyle(.compound.textPrimary)
            .lineLimit(2)
        } icon: {
            CompoundIcon(icon, size: .medium, relativeTo: .body)
                .foregroundColor(.compound.iconPrimary)
                .scaledPadding(6)
                .background(.compound.iconOnSolidPrimary,
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .labelStyle(.custom(spacing: 8, alignment: .center))
        .padding(.horizontal, 4) // Add to the styler's padding of 8, as we use the default insets for the caption.
    }
}

// MARK: - Previews

struct FileRoomTimelineView_Previews: PreviewProvider, TestablePreview {
    static let viewModel = TimelineViewModel.mock
    
    static var previews: some View {
        VStack(spacing: 20.0) {
            FileRoomTimelineView(timelineItem: makeItem(filename: "document.pdf"))
            
            FileRoomTimelineView(timelineItem: makeItem(filename: "document.pdf",
                                                        fileSize: 3 * 1024 * 1024))
            
            FileRoomTimelineView(timelineItem: makeItem(filename: "very very very very long named document.pdf",
                                                        fileSize: 3 * 1024 * 1024))
            
            FileRoomTimelineView(timelineItem: makeItem(filename: "spreadsheet.xlsx",
                                                        fileSize: 17 * 1024,
                                                        caption: "The important figures you asked me to send over."))
            
            FileRoomTimelineView(timelineItem: makeItem(filename: "document.txt",
                                                        fileSize: 456,
                                                        caption: "Plain caption",
                                                        formattedCaption: "Formatted caption"))
        }
        .environmentObject(viewModel.context)
    }
    
    static func makeItem(filename: String,
                         fileSize: UInt? = nil,
                         caption: String? = nil,
                         formattedCaption: AttributedString? = nil) -> FileRoomTimelineItem {
        .init(id: .randomEvent,
              timestamp: .mock,
              isOutgoing: false,
              isEditable: false,
              canBeRepliedTo: true,
              sender: .init(id: "Bob"),
              content: .init(filename: filename,
                             caption: caption,
                             formattedCaption: formattedCaption,
                             source: nil,
                             fileSize: fileSize,
                             thumbnailSource: nil,
                             contentType: nil))
    }
}
