//
// Vault fork — gold seal shown next to the display name of KYC-verified users.
//
// Server-attested via VaultVerifiedRegistry and rendered in a dedicated slot next to
// the name (never inside the name text) so it cannot be spoofed via display names.
// Distinct from VerificationBadge, which is the E2E crypto identity check.
//

import SwiftUI

struct VaultVerifiedBadge: View {
    let userID: String
    var font: Font = .compound.bodyMD

    @ObservedObject var registry = VaultVerifiedRegistry.shared

    var body: some View {
        if registry.isVerified(userID) {
            Image(systemName: "checkmark.seal.fill")
                .font(font)
                .foregroundStyle(VaultPalette.gold)
                .accessibilityLabel("Profilo verificato")
        }
    }
}

struct VaultVerifiedBadge_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VaultVerifiedBadge(userID: "@alice:iswiss.ch")
    }
}
