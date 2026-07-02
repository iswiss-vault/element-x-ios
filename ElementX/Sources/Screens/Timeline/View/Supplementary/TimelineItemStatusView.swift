//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct TimelineItemStatusView: View {
    let timelineItem: EventBasedTimelineItemProtocol
    let adjustedDeliveryStatus: TimelineItemDeliveryStatus?
    @EnvironmentObject private var context: TimelineViewModel.Context
    
    var body: some View {
        mainContent
    }
    
    private var hasBeenRead: Bool {
        // Vault: WhatsApp-style propagation — a message is read if the recipient's read receipt is on
        // it OR on any later message, not only when the receipt lands on this exact item.
        context.viewState.isOutgoingMessageRead(timelineItem.id)
    }

    @ViewBuilder
    private var mainContent: some View {
        if context.viewState.timelineKind == .pinned {
            // Do not display any status when is a pinned events timeline
            EmptyView()
        } else if timelineItem.isOutgoing {
            // Vault — WhatsApp-style delivery/read indicator on our own messages (match Android).
            deliveryStatusBadge
        }
    }

    @ViewBuilder
    var deliveryStatusBadge: some View {
        switch adjustedDeliveryStatus {
        case .sending:
            TimelineDeliveryStatusView(deliveryStatus: .sending)
        case .sent, .none:
            // Grey double-check once delivered, gold double-check once read.
            VaultDeliveryDoubleCheckView(isRead: hasBeenRead)
        case .sendingFailed:
            // Bubbles handle the case internally
            EmptyView()
        }
    }
}
