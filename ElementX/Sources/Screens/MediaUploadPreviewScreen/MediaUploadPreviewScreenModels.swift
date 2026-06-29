//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import UIKit

enum MediaUploadPreviewScreenViewModelAction {
    case dismiss
}

struct MediaUploadPreviewScreenViewState: BindableState {
    let mediaURLs: [URL]
    let title: String?
    let shouldShowCaptionWarning: Bool
    let isRoomEncrypted: Bool
    var shouldDisableInteraction = false
    
    var mediaEditVersion = 0
    
    var bindings: MediaUploadPreviewScreenBindings
}

struct MediaUploadPreviewScreenBindings: BindableState {
    /// One caption per media item, aligned with `mediaURLs` by index, so each photo can carry its
    /// own caption (matching Android). Index 0 is seeded with any caption carried over from the composer.
    var captions: [NSAttributedString]
    /// Vault: send the media as a view-once (ephemeral) attachment.
    var isViewOnce = false
    /// Vault: seal the file with a passphrase (sealed document) before sending.
    var isSealed = false
    var sealedPassphrase = ""
    var presendCallback: (() -> Void)?
    var selectedRange = NSRange(location: 0, length: 0)

    var isPresentingMediaCaptionWarning = false
    var isPresentingMediaEditor = false
    var isPresentingSealedPassphrasePrompt = false
    var alertInfo: AlertInfo<MediaUploadPreviewAlertType>?
}

enum MediaUploadPreviewAlertType: Hashable {
    case maxUploadSizeUnknown
    case maxUploadSizeExceeded(limit: UInt)
}

enum MediaUploadPreviewScreenViewAction {
    case send
    case cancel
    case editedMedia(image: UIImage, index: Int)
}
