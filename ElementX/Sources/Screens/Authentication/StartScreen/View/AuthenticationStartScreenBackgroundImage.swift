//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// The background gradient shown on the launch, splash and onboarding screens.
/// Vault: a warm rosé→ivory gradient (kept light so the dark onboarding text stays
/// legible) instead of Element's teal mesh image.
struct AuthenticationStartScreenBackgroundImage: View {
    var body: some View {
        LinearGradient(stops: [
            .init(color: VaultPalette.color(light: 0xF1DEE3, dark: 0x2C2024), location: 0),
            .init(color: VaultPalette.canvas, location: 0.5),
            .init(color: VaultPalette.canvas, location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
