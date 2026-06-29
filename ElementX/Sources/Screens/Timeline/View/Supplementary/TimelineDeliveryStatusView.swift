//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct TimelineDeliveryStatusView: View {
    enum Status {
        case sending
        case sent
    }
    
    let deliveryStatus: Status
    
    private var icon: CompoundIcon {
        switch deliveryStatus {
        case .sending:
            return CompoundIcon(\.circle, size: .xSmall, relativeTo: .compound.bodyMD)
        case .sent:
            return CompoundIcon(\.checkCircle, size: .xSmall, relativeTo: .compound.bodyMD)
        }
    }
    
    var body: some View {
        icon
            .foregroundColor(.compound.iconSecondary)
            .accessibilityLabel(accessibilityLabel)
    }
    
    private var accessibilityLabel: String {
        switch deliveryStatus {
        case .sending:
            return L10n.commonSending
        case .sent:
            return L10n.commonSent
        }
    }
}

/// Vault — WhatsApp-style double-check shown on our own messages: a grey double tick once the
/// message is delivered (accepted by the server) and a Cartier-gold double tick once it's read.
/// Mirrors the Android `TimelineItemReadReceiptView` / `DoubleCheckIcon`.
struct VaultDeliveryDoubleCheckView: View {
    let isRead: Bool

    private var size: CGFloat { isRead ? 20 : 16 }
    private var tint: Color { isRead ? VaultPalette.goldDeep : .compound.iconSecondary }

    var body: some View {
        // Two overlapping checks form the double tick; the overlap stays proportional to the size.
        let overlap = size * 5 / 16
        ZStack(alignment: .leading) {
            checkIcon
            checkIcon
                .padding(.leading, overlap)
        }
        .padding(2)
        .accessibilityElement()
        .accessibilityLabel(isRead ? L10n.tr("Localizable", "vault_read") : L10n.tr("Localizable", "vault_delivered"))
    }

    private var checkIcon: some View {
        CompoundIcon(\.check, size: isRead ? .small : .xSmall, relativeTo: .compound.bodyMD)
            .foregroundStyle(tint)
    }
}

struct TimelineDeliveryStatusView_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(spacing: 8) {
            TimelineDeliveryStatusView(deliveryStatus: .sending)
            TimelineDeliveryStatusView(deliveryStatus: .sent)
        }
    }
}
