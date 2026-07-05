//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// iSwiss Vault — a faint, repeated diagonal watermark of the reader's id + today's date, painted
/// over the chat timeline and the full-screen media viewer so screenshots are traceable.
///
/// Display-only: `allowsHitTesting(false)` means it never intercepts taps/scroll below.
struct VaultWatermark: View {
    /// The reader's id; the server part (":server") is dropped for a cleaner label.
    let userID: String
    /// Force the light (ivory) ink for always-dark viewers (e.g. the media viewer). Nil = follow theme.
    var onDark: Bool?

    @Environment(\.colorScheme) private var colorScheme

    private var text: String {
        let local = userID.split(separator: ":").first.map(String.init) ?? userID
        let formatter = DateFormatter()
        formatter.dateFormat = "dd-MM-yyyy"
        return "\(local) · \(formatter.string(from: Date()))"
    }

    private var ink: Color {
        // Dense tiling overlaps a lot, so keep each glyph very faint — a background texture, not
        // text that competes with the messages.
        // Bordeaux over the ivory light background has far lower contrast than ivory-over-dark, so it
        // needs a higher opacity to stay legible.
        let dark = onDark ?? (colorScheme == .dark)
        return dark
            ? Color(red: 0.94, green: 0.91, blue: 0.87).opacity(0.027) // ivory on dark
            : Color(red: 0.42, green: 0.12, blue: 0.16).opacity(0.06) // bordeaux on light
    }

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.rotate(by: .degrees(-30))
            // Small type so the (long) id string tiles into a fine, dense wallpaper without overlap.
            let resolved = context.resolve(Text(text).font(.system(size: 8, weight: .semibold)).foregroundColor(ink))
            // Dense WhatsApp-wallpaper-style tiling with staggered alternate rows.
            let stepX: CGFloat = 120
            let stepY: CGFloat = 32
            var row = 0
            var y = -size.height
            while y < size.height {
                let rowOffset = row.isMultiple(of: 2) ? 0 : stepX / 2
                var x = -size.width + rowOffset
                while x < size.width {
                    context.draw(resolved, at: CGPoint(x: x, y: y), anchor: .center)
                    x += stepX
                }
                y += stepY
                row += 1
            }
        }
        .allowsHitTesting(false)
    }
}
