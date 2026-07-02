//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import CompoundDesignTokens
import SwiftUI

public extension Color {
    /// The colours used by Element as defined in Compound Design Tokens.
    static let compound = CompoundColors()
}

public extension ShapeStyle where Self == Color {
    /// The colours used by Element as defined in Compound Design Tokens.
    static var compound: CompoundColors {
        Self.compound
    }
}

/// The colours used by Element as defined in Compound Design Tokens.
/// This struct contains only the colour tokens in a more usable form.
@Observable
@dynamicMemberLookup
public class CompoundColors {
    /// The base colour tokens that form the palette of available colours.
    ///
    /// Normally these shouldn't be necessary, however in practice we may need
    /// access for temporary tokens while waiting for official ones to be formalised.
    private static let coreTokens = CompoundCoreColorTokens.self
    /// The main semantic tokens generated from the Style Dictionary.
    private let tokens: CompoundColorTokens
    /// Runtime overrides for the `tokens` property.
    private var overrides = [KeyPath<CompoundColorTokens, Color>: Color]()
    
    public subscript(dynamicMember keyPath: KeyPath<CompoundColorTokens, Color>) -> Color {
        overrides[keyPath] ?? tokens[keyPath: keyPath]
    }
    
    /// Customise the colour at the specified key path with the supplied colour.
    /// Supplying `nil` as the colour will remove any existing customisation.
    public func override(_ keyPath: KeyPath<CompoundColorTokens, Color>, with color: Color?) {
        overrides[keyPath] = color
    }
    
    init() {
        let tokens = CompoundColorTokens()
        self.tokens = tokens

        // Vault: avatar/decorative colours in the brand palette (bordeaux / rosé / gold on ivory),
        // matching Vault Android (compound AvatarColors.kt) instead of Element's multi-hue set.
        decorativeColors = [
            .init(background: Color(vaultHex: 0x6B1F2A), text: Color(vaultHex: 0xFAF7F2)),
            .init(background: Color(vaultHex: 0xA8506B), text: Color(vaultHex: 0xFAF7F2)),
            .init(background: Color(vaultHex: 0xC5A572), text: Color(vaultHex: 0x6B1F2A)),
            .init(background: Color(vaultHex: 0x4E1620), text: Color(vaultHex: 0xD4B677)),
            .init(background: Color(vaultHex: 0x8A3F58), text: Color(vaultHex: 0xFAF7F2)),
            .init(background: Color(vaultHex: 0xD4B677), text: Color(vaultHex: 0x6B1F2A))
        ]

        // Note: overrides below must run after all stored properties are initialised (they call `self`).

        // Vault: rebrand Element's green accent to the Vault bordeaux across the semantic palette,
        // for light and dark (mirrors Vault Android's green→bordeaux core remap). Success stays green.
        let accent = Self.vaultDynamic(light: 0x6B1F2A, dark: 0xA53A4B)
        let accentHovered = Self.vaultDynamic(light: 0x5A1A23, dark: 0xB8475A)
        let accentPressed = Self.vaultDynamic(light: 0x4E1620, dark: 0xC25366)
        override(\.bgAccentRest, with: accent)
        override(\.bgAccentHovered, with: accentHovered)
        override(\.bgAccentPressed, with: accentPressed)
        override(\.bgAccentSelected, with: Self.vaultDynamic(light: 0x6B1F2A, dark: 0xA53A4B, alpha: 0.11))
        override(\.iconAccentPrimary, with: accent)
        override(\.iconAccentTertiary, with: accent)
        override(\.textActionAccent, with: accent)

        // Vault: warm brand backgrounds + text — light ivory / dark warm brown, surfaces and
        // secondary text from the Vault palette. Semantic colours (critical red, success green) untouched.
        override(\.bgCanvasDefault, with: Self.vaultDynamic(light: 0xFAF7F2, dark: 0x1A1614))
        override(\.bgCanvasDefaultLevel1, with: Self.vaultDynamic(light: 0xF0E9DD, dark: 0x252220))
        override(\.bgActionSecondaryRest, with: Self.vaultDynamic(light: 0xFAF7F2, dark: 0x1A1614))
        override(\.bgSubtlePrimary, with: Self.vaultDynamic(light: 0xF0E9DD, dark: 0x252220))
        override(\.bgSubtleSecondary, with: Self.vaultDynamic(light: 0xEAE1D2, dark: 0x2E2A26))
        override(\.textPrimary, with: Self.vaultDynamic(light: 0x1A1614, dark: 0xF0E9DD))
        override(\.textSecondary, with: Self.vaultDynamic(light: 0x6B6259, dark: 0xA89F94))
    }
    
    // MARK: - Decorative Colors
    
    // Used to determine the background and text colors of avatars, usernames etc.
    
    let decorativeColors: [DecorativeColor]
    
    public func decorativeColor(for contentID: String) -> DecorativeColor {
        decorativeColors[contentID.hashCode]
    }

    /// Vault: a colour that resolves to a different brand hex in light vs dark mode.
    private static func vaultDynamic(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(vaultHex: dark, alpha: alpha) : UIColor(vaultHex: light, alpha: alpha)
        })
    }
    
    // MARK: - Awaiting Semantic Tokens
    
    // swiftformat:disable numberFormatting
    /// This token is a placeholder and hasn't been finalised.
    @available(iOS, deprecated: 100000.0, message: "This token should be generated by now.")
    public let _bgBubbleIncoming = Color(UIColor { $0.isLight ? UIColor(coreTokens.gray300) : UIColor(coreTokens.gray400) })
    /// This token is a placeholder and hasn't been finalised.
    @available(iOS, deprecated: 100000.0, message: "This token should be generated by now.")
    public let _bgBubbleOutgoing = Color(UIColor { $0.isLight ? UIColor(coreTokens.gray400) : UIColor(coreTokens.gray500) })
    /// This token is a placeholder and hasn't been finalised.
    @available(iOS, deprecated: 100000.0, message: "This token should be generated by now.")
    public let _bgCodeBlock = coreTokens.gray100
    /// This token is a placeholder and hasn't been finalised.
    @available(iOS, deprecated: 100000.0, message: "This token should be generated by now.")
    public let _borderInteractiveSecondaryAlpha = coreTokens.alphaGray600
    /// This token is a placeholder and hasn't been finalised.
    @available(iOS, deprecated: 100000.0, message: "This token should be generated by now.")
    public let _bgSubtleSecondaryAlpha = coreTokens.alphaGray300
    /// This token is a placeholder and hasn't been finalised.
    @available(iOS, deprecated: 100000.0, message: "This token should be generated by now.")
    public let _bgCriticalSubtleAlpha = coreTokens.alphaRed300
    /// This token is a placeholder and hasn't been finalised.
    @available(iOS, deprecated: 100000.0, message: "This token should be generated by now.")
    public let _bgEmptyItemAlpha = coreTokens.alphaGray500
    // swiftformat:enable numberFormatting
}

private extension UITraitCollection {
    /// Whether or not the trait collection contains a `userInterfaceStyle` of `.light`.
    var isLight: Bool {
        userInterfaceStyle == .light
    }
}

public struct DecorativeColor: Equatable {
    public let background: Color
    public let text: Color
}

private extension Color {
    init(vaultHex hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

private extension UIColor {
    convenience init(vaultHex hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

private extension String {
    /// Calculates a numeric hash same as Element Web
    /// See original function here https://github.com/matrix-org/matrix-react-sdk/blob/321dd49db4fbe360fc2ff109ac117305c955b061/src/utils/FormattingUtils.js#L47
    var hashCode: Int {
        let characterCodeSum = reduce(0) { sum, character in
            sum + Int(character.unicodeScalars.first?.value ?? 0)
        }
        return characterCodeSum % Color.compound.decorativeColors.count
    }
}
