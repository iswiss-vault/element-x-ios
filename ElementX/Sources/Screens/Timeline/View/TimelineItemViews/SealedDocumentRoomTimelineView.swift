//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Vault: renders a received sealed-document attachment as a gold lock badge. Tapping it asks for
/// the passphrase, downloads and decrypts the file (interoperable with Android's SealedDocument),
/// then opens the plaintext in a QuickLook preview.
struct SealedDocumentRoomTimelineView: View {
    @Environment(\.timelineContext) private var context
    let timelineItem: FileRoomTimelineItem

    @State private var isPresentingPassphrasePrompt = false
    @State private var passphrase = ""
    @State private var errorMessage: String?
    @State private var isOpening = false
    @State private var previewItem: MediaPreviewItem?

    var body: some View {
        TimelineStyler(timelineItem: timelineItem) {
            sealedFilePreview
                .onTapGesture {
                    guard !isOpening else { return }
                    errorMessage = nil
                    passphrase = ""
                    isPresentingPassphrasePrompt = true
                }
                .accessibilityLabel(L10n.tr("Localizable", "sealed_document"))
        }
        .alert(L10n.tr("Localizable", "sealed_document"), isPresented: $isPresentingPassphrasePrompt) {
            SecureField(L10n.tr("Localizable", "sealed_document_code_placeholder"), text: $passphrase)
            Button(L10n.tr("Localizable", "sealed_document_open_action")) { Task { await open() } }
            Button(L10n.actionCancel, role: .cancel) { passphrase = "" }
        } message: {
            Text(errorMessage ?? L10n.tr("Localizable", "sealed_document_open"))
        }
        .interactiveQuickLook(item: $previewItem, allowEditing: false)
    }

    private var sealedFilePreview: some View {
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.tr("Localizable", "sealed_document"))
                    .foregroundStyle(.compound.textPrimary)
                    .font(.compound.bodyLG)
                Text(isOpening ? L10n.tr("Localizable", "sealed_document_opening") : (timelineItem.content.caption ?? ""))
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }
            .lineLimit(2)
        } icon: {
            // Vault — gold lock badge with a bordeaux icon (the brand gold + bordeaux pairing).
            CompoundIcon(\.lockSolid, size: .medium, relativeTo: .body)
                .foregroundColor(VaultPalette.bordeaux)
                .scaledPadding(6)
                .background(VaultPalette.gold, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .labelStyle(.custom(spacing: 8, alignment: .center))
        .padding(.horizontal, 4)
    }

    private func open() async {
        let code = passphrase
        passphrase = ""
        guard !code.isEmpty, let source = timelineItem.content.source, let mediaProvider = context?.mediaProvider else {
            return
        }

        isOpening = true
        defer { isOpening = false }

        switch await mediaProvider.loadFileFromSource(source, filename: timelineItem.content.filename) {
        case .success(let handle):
            guard let fileURL = handle.url, let data = try? Data(contentsOf: fileURL) else {
                presentError(L10n.tr("Localizable", "sealed_document_open_error"))
                return
            }
            switch SealedDocument.openFile(container: data, passphrase: code) {
            case .success(let file):
                presentDecrypted(file)
            case .failure(.wrongPassphrase):
                presentError(L10n.tr("Localizable", "sealed_document_wrong_code"))
            case .failure:
                presentError(L10n.tr("Localizable", "sealed_document_open_error"))
            }
        case .failure:
            presentError(L10n.tr("Localizable", "sealed_document_open_error"))
        }
    }

    private func presentDecrypted(_ file: SealedFile) {
        do {
            let directory = URL.temporaryDirectory.appendingPathComponent("sealed", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let outputURL = directory.appendingPathComponent(file.filename.isEmpty ? "document" : file.filename)
            try file.content.write(to: outputURL, options: .atomic)
            previewItem = MediaPreviewItem(file: .unmanaged(url: outputURL), title: file.filename)
        } catch {
            presentError(L10n.tr("Localizable", "sealed_document_open_error"))
        }
    }

    private func presentError(_ message: String) {
        errorMessage = message
        isPresentingPassphrasePrompt = true
    }
}
