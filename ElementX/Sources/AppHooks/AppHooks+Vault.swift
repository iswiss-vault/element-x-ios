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

        // Ivory canvas + warm surfaces (never pure white / pure black).
        let canvas = VaultColor.dynamic(light: 0xFAF7F2, dark: 0x1A1614)
        let surface = VaultColor.dynamic(light: 0xF0E9DD, dark: 0x252220)
        colors.override(\.bgCanvasDefault, with: Color(canvas))
        colors.override(\.bgCanvasDefaultLevel1, with: Color(canvas))
        colors.override(\.bgSubtleSecondary, with: Color(surface))
        uiColors.override(\.bgCanvasDefault, with: canvas)
        uiColors.override(\.bgCanvasDefaultLevel1, with: canvas)
        uiColors.override(\.bgSubtleSecondary, with: surface)

        colors.override(\.bgAccentRest, with: Color(accentRest))
        colors.override(\.bgAccentHovered, with: Color(accentHovered))
        colors.override(\.bgAccentPressed, with: Color(accentPressed))
        // Primary action buttons (Element black) -> Vault bordeaux.
        colors.override(\.bgActionPrimaryRest, with: Color(accentRest))
        colors.override(\.bgActionPrimaryHovered, with: Color(accentHovered))
        colors.override(\.bgActionPrimaryPressed, with: Color(accentPressed))
        // Text/icons on the solid bordeaux buttons must stay ivory in both modes
        // (Element's dark value was dark, intended for its near-white dark button).
        let onBordeaux = VaultColor.dynamic(light: 0xF0E9DD, dark: 0xF0E9DD)
        colors.override(\.textOnSolidPrimary, with: Color(onBordeaux))
        uiColors.override(\.textOnSolidPrimary, with: onBordeaux)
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
    /// `nonisolated` is required: UIKit resolves the dynamic provider closure off the
    /// main thread (e.g. HDR colour resolution), so it must not be `@MainActor`-isolated.
    nonisolated static func dynamic(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light) }
    }
}

private extension UIColor {
    nonisolated convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                  green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255,
                  alpha: 1)
    }
}

#endif
