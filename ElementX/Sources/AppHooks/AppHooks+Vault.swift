//
// Vault fork — branding overrides.
// Applies the Vault palette on top of Compound via the official hooks.
//

import Compound
import SwiftUI
import UIKit

extension AppHooks {
    func setUp() {
        #if IS_MAIN_APP
        registerCompoundHook(VaultCompoundHook())
        #endif
    }
}

#if IS_MAIN_APP

/// Overrides Compound's accent (Element green) with the Vault bordeaux.
/// Success colours are intentionally left green — only the brand accent changes.
struct VaultCompoundHook: CompoundHookProtocol {
    @MainActor
    func override(colors: CompoundColors, uiColors: CompoundUIColors) {
        // Bordeaux brand palette (light / dark).
        let accentRest = VaultColor.dynamic(light: 0x6B1F2A, dark: 0xA53A4B)
        let accentHovered = VaultColor.dynamic(light: 0x5C1B24, dark: 0xB85060)
        let accentPressed = VaultColor.dynamic(light: 0x4D161E, dark: 0x8A2F3D)

        colors.override(\.bgAccentRest, with: Color(accentRest))
        colors.override(\.bgAccentHovered, with: Color(accentHovered))
        colors.override(\.bgAccentPressed, with: Color(accentPressed))
        // Primary action buttons (Element black) -> Vault bordeaux.
        colors.override(\.bgActionPrimaryRest, with: Color(accentRest))
        colors.override(\.bgActionPrimaryHovered, with: Color(accentHovered))
        colors.override(\.bgActionPrimaryPressed, with: Color(accentPressed))
        colors.override(\.iconAccentPrimary, with: Color(accentRest))
        colors.override(\.iconAccentTertiary, with: Color(accentRest))
        colors.override(\.textActionAccent, with: Color(accentRest))
        colors.override(\.borderAccentPrimary, with: Color(accentRest))

        uiColors.override(\.bgAccentRest, with: accentRest)
        uiColors.override(\.bgAccentHovered, with: accentHovered)
        uiColors.override(\.bgAccentPressed, with: accentPressed)
        uiColors.override(\.bgActionPrimaryRest, with: accentRest)
        uiColors.override(\.bgActionPrimaryHovered, with: accentHovered)
        uiColors.override(\.bgActionPrimaryPressed, with: accentPressed)
        uiColors.override(\.iconAccentPrimary, with: accentRest)
        uiColors.override(\.iconAccentTertiary, with: accentRest)
        uiColors.override(\.textActionAccent, with: accentRest)
        uiColors.override(\.borderAccentPrimary, with: accentRest)
    }
}

private enum VaultColor {
    /// Builds a light/dark adaptive `UIColor` from two RGB hex values.
    static func dynamic(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light) }
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                  green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255,
                  alpha: 1)
    }
}

#endif
