//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct JoinCallButton: View {
    let isVoiceCall: Bool
    // Vault: in a DM you answer the peer's call, in a group you join the call.
    var isDM = false
    let action: () -> Void

    // Vault: WhatsApp-like green pill for the call affordance, matching Android.
    private var title: String {
        isDM ? L10n.tr("Localizable", "vault_call_answer") : L10n.actionJoin
    }

    var body: some View {
        if #available(iOS 26, *) {
            glassButton
        } else {
            customButton
        }
    }

    var glassButton: some View {
        Button(action: action) {
            // Use an HStack on iOS 26 as .labelStyle(.titleAndIcon) doesn't
            // seem to have any effect on a label in the navigation bar 🤷‍♂️
            HStack(spacing: 6) {
                CompoundIcon(isVoiceCall ? \.voiceCallSolid : \.videoCallSolid)
                Text(title)
                    .padding(.trailing, 4)
            }
            .font(.compound.bodyLG.weight(.medium))
            .foregroundStyle(.compound.textOnSolidPrimary)
        }
        .tint(.compound.iconSuccessPrimary)
        .backportButtonStyleGlassProminent()
        .accessibilityLabel(L10n.a11yJoinCall)
    }

    var customButton: some View {
        Button(action: action) {
            Label(title, icon: isVoiceCall ? \.voiceCallSolid : \.videoCallSolid)
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(CustomStyle())
        .accessibilityLabel(L10n.a11yJoinCall)
    }

    struct CustomStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(.horizontal, 16.0)
                .padding(.vertical, 4.0)
                .foregroundColor(.compound.textOnSolidPrimary)
                .background(Color.compound.iconSuccessPrimary)
                .clipShape(Capsule())
        }
    }
}

// MARK: - Previews

struct JoinCallButton_Previews: PreviewProvider {
    static var previews: some View {
        ElementNavigationStack {
            Color.clear
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        JoinCallButton(isVoiceCall: false) { }
                    }
                }
        }
        .previewDisplayName("Join Video Call")
        
        ElementNavigationStack {
            Color.clear
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        JoinCallButton(isVoiceCall: true) { }
                    }
                }
        }
        .previewDisplayName("Join Audio Call")
    }
}
