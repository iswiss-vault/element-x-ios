//
// Vault fork — the "certificate" behind the gold seal: tapping the badge on a profile
// opens this sheet with the certified legal name and the verification date.
//

import Compound
import SwiftUI

struct VaultVerifiedCertificateSheet: View {
    let userID: String
    let info: VaultVerifiedInfo

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(VaultPalette.gold)
                .padding(.bottom, 16)

            Text("Profilo verificato")
                .font(.compound.headingMDBold)
                .foregroundStyle(.compound.textPrimary)
                .padding(.bottom, 12)

            Text(info.legalName)
                .font(.compound.headingLGBold)
                .foregroundStyle(.compound.textPrimary)

            Text(userID.withoutMatrixDomain)
                .font(.compound.bodyLG)
                .foregroundStyle(.compound.textSecondary)
                .padding(.bottom, 16)

            Text("Identità verificata da iSwiss")
                .font(.compound.bodyMDSemibold)
                .foregroundStyle(.compound.textPrimary)

            if let date = formattedVerificationDate {
                Text("Verificata il \(date)")
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)
            }

            Text("Il nome di questo profilo è certificato e non può essere modificato.")
                .font(.compound.bodySM)
                .foregroundStyle(.compound.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 16)
        }
        .padding(24)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private var formattedVerificationDate: String? {
        guard let date = try? Date(info.verifiedAt, strategy: .iso8601) else { return nil }
        return date.formatted(date: .long, time: .omitted)
    }
}

struct VaultVerifiedCertificateSheet_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VaultVerifiedCertificateSheet(userID: "@alice:iswiss.ch",
                                      info: .init(legalName: "Alice Rossi", verifiedAt: "2026-07-07T10:00:00Z"))
    }
}
