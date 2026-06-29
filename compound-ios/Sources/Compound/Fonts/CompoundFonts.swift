//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

public extension Font {
    /// The fonts used by Element as defined in Compound Design Tokens.
    static let compound = CompoundFonts()
}

/// A manual mapping of the Compound font styles to iOS styles. This will be
/// generated directly from the style dictionary in the future.
public struct CompoundFonts {
    // Vault: use Switzer (the brand UI typeface) instead of the system font, scaling with
    // Dynamic Type relative to the matching text style. Weights map to the bundled Switzer faces.
    public let bodyXS = Self.switzer(.regular, 12, relativeTo: .caption)
    public let bodyXSSemibold = Self.switzer(.semibold, 12, relativeTo: .caption)
    public let bodySM = Self.switzer(.regular, 13, relativeTo: .footnote)
    public let bodySMSemibold = Self.switzer(.semibold, 13, relativeTo: .footnote)
    public let bodyMD = Self.switzer(.regular, 15, relativeTo: .subheadline)
    public let bodyMDSemibold = Self.switzer(.semibold, 15, relativeTo: .subheadline)
    public let bodyLG = Self.switzer(.regular, 17, relativeTo: .body)
    public let bodyLGSemibold = Self.switzer(.semibold, 17, relativeTo: .body)
    public let headingSM = Self.switzer(.regular, 20, relativeTo: .title3)
    public let headingSMSemibold = Self.switzer(.semibold, 20, relativeTo: .title3)
    public let headingMD = Self.switzer(.regular, 22, relativeTo: .title2)
    public let headingMDBold = Self.switzer(.bold, 22, relativeTo: .title2)
    public let headingLG = Self.switzer(.regular, 28, relativeTo: .title)
    public let headingLGBold = Self.switzer(.bold, 28, relativeTo: .title)
    public let headingXL = Self.switzer(.regular, 34, relativeTo: .largeTitle)
    public let headingXLBold = Self.switzer(.bold, 34, relativeTo: .largeTitle)

    private enum SwitzerWeight: String {
        case regular = "Switzer-Regular"
        case medium = "Switzer-Medium"
        case semibold = "Switzer-Semibold"
        case bold = "Switzer-Bold"
    }

    private static func switzer(_ weight: SwitzerWeight, _ size: CGFloat, relativeTo textStyle: Font.TextStyle) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: textStyle)
    }
}

public extension Font.TextStyle {
    /// The text styles used by Element as defined in Compound Design Tokens.
    static let compound = CompoundTextStyles()
}

/// A manual mapping of the Compound font styles to iOS text styles. This is useful
/// for `@ScaledMetric` along with modifiers such as `scaledPadding` etc.
public struct CompoundTextStyles {
    public let bodyXS = Font.TextStyle.caption
    public let bodySM = Font.TextStyle.footnote
    public let bodyMD = Font.TextStyle.subheadline
    public let bodyLG = Font.TextStyle.body
    public let headingSM = Font.TextStyle.title3
    public let headingMD = Font.TextStyle.title2
    public let headingLG = Font.TextStyle.title
    public let headingXL = Font.TextStyle.largeTitle
}
