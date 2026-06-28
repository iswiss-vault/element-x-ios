//
// Vault fork — brand palette (single source of truth).
//
// Mirrors the Vault Android palette. All members are `nonisolated`: adaptive
// UIColors are resolved by UIKit off the main thread (e.g. HDR resolution), so
// the dynamic-provider closures must not be `@MainActor`-isolated.
//

import SwiftUI
import UIKit

enum VaultPalette {
    // MARK: - Brand colours (light / dark)

    /// Bordeaux — user bubbles, primary buttons, accents.
    nonisolated static var bordeaux: Color { color(light: 0x6B1F2A, dark: 0xA53A4B) }
    nonisolated static var bordeauxHovered: Color { color(light: 0x5C1B24, dark: 0xB85060) }
    nonisolated static var bordeauxPressed: Color { color(light: 0x4D161E, dark: 0x8A2F3D) }
    /// Ivory content shown on top of bordeaux (text/icons in outgoing bubbles & buttons).
    nonisolated static var onBordeaux: Color { color(light: 0xF0E9DD, dark: 0xF0E9DD) }
    /// Secondary (muted ivory) content on bordeaux — timestamps, send info.
    nonisolated static var onBordeauxSecondary: Color { color(light: 0xC9BCA9, dark: 0xC9BCA9) }
    /// Link colour inside bordeaux bubbles.
    nonisolated static var linkOnBordeaux: Color { color(light: 0xBFD0FF, dark: 0xBFD0FF) }
    nonisolated static var onBordeauxUISecondary: UIColor { uiColor(light: 0xC9BCA9, dark: 0xC9BCA9) }
    /// Gold — reserved for the send button & key "signature" actions.
    nonisolated static var gold: Color { color(light: 0xC5A572, dark: 0xD4B677) }
    /// Slightly deeper gold used for read receipts / waveforms.
    nonisolated static var goldDeep: Color { color(light: 0xB8923F, dark: 0xE6C56A) }
    /// Ivory canvas + warm surface.
    nonisolated static var canvas: Color { color(light: 0xFAF7F2, dark: 0x1A1614) }
    nonisolated static var surface: Color { color(light: 0xF0E9DD, dark: 0x252220) }

    // MARK: - UIColor variants (for token overrides / UIKit)

    nonisolated static var bordeauxUI: UIColor { uiColor(light: 0x6B1F2A, dark: 0xA53A4B) }
    nonisolated static var bordeauxHoveredUI: UIColor { uiColor(light: 0x5C1B24, dark: 0xB85060) }
    nonisolated static var bordeauxPressedUI: UIColor { uiColor(light: 0x4D161E, dark: 0x8A2F3D) }
    nonisolated static var onBordeauxUI: UIColor { uiColor(light: 0xF0E9DD, dark: 0xF0E9DD) }
    nonisolated static var canvasUI: UIColor { uiColor(light: 0xFAF7F2, dark: 0x1A1614) }
    nonisolated static var surfaceUI: UIColor { uiColor(light: 0xF0E9DD, dark: 0x252220) }

    // MARK: - Builders

    /// An adaptive `UIColor` from two RGB hex values, with optional alpha applied
    /// inside the provider closure so it stays adaptive.
    nonisolated static func uiColor(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor { trait in
            let rgb = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                           green: CGFloat((rgb >> 8) & 0xFF) / 255,
                           blue: CGFloat(rgb & 0xFF) / 255,
                           alpha: alpha)
        }
    }

    nonisolated static func color(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(uiColor(light: light, dark: dark, alpha: alpha))
    }
}

// MARK: - Environment

private struct VaultBubbleIsOutgoingKey: EnvironmentKey {
    nonisolated static let defaultValue = false
}

extension EnvironmentValues {
    /// True for content rendered inside an outgoing (bordeaux) message bubble, so
    /// text/links can switch to the ivory-on-bordeaux palette.
    var vaultBubbleIsOutgoing: Bool {
        get { self[VaultBubbleIsOutgoingKey.self] }
        set { self[VaultBubbleIsOutgoingKey.self] = newValue }
    }
}
