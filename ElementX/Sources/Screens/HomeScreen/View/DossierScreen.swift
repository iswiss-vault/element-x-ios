//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import LocalAuthentication
import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// iSwiss Vault — the hidden dossier screen, ported from Android. Gated by FaceID/passcode, shows
/// files encrypted at rest, blurred when the app is backgrounded. The `real` vault also lets the
/// user set the main / decoy codes and generate a recovery key.
struct DossierScreen: View {
    let mode: DossierMode
    /// The current Matrix user id — the salt for the portable, code-derived master key.
    let userID: String
    let onClose: () -> Void

    @Environment(\.scenePhase) private var scenePhase

    @State private var authenticated = false
    @State private var entries: [DossierEntry] = []
    @State private var photosPickerItem: PhotosPickerItem?
    @State private var showPhotosPicker = false
    @State private var showFileImporter = false
    @State private var previewURL: URL?

    @State private var codeAlert: CodeAlert?
    @State private var codeText = ""
    @State private var recoveryKey: String?
    @State private var toast: String?
    @State private var noteDraft: NoteDraft?
    @State private var renameEntry: DossierEntry?
    @State private var renameText = ""
    @State private var pendingDelete: DossierEntry?
    @AppStorage("dossierListView") private var isListView = false

    private let service = DossierService.shared
    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 8)]

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Dossier riservato")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        .task { await authenticate() }
        .overlay {
            if scenePhase != .active {
                Color.compound.bgCanvasDefault.ignoresSafeArea()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // Re-lock and wipe decrypted files when the app leaves the foreground (matches Android auto-lock).
            if phase == .background {
                authenticated = false
                wipeDecryptedTemp()
            }
        }
        .onDisappear { wipeDecryptedTemp() }
        .photosPicker(isPresented: $showPhotosPicker, selection: $photosPickerItem, matching: .images)
        .onChange(of: photosPickerItem) { _, item in importPhoto(item) }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.pdf, .item]) { importFile($0) }
        .quickLookPreview($previewURL)
        .sheet(item: $noteDraft) { draft in
            DossierNoteEditor(draft: draft) { title, rtf in
                if let id = draft.id {
                    service.update(mode, id: id, displayName: title.isEmpty ? "Nota" : title, content: rtf ?? Data())
                } else {
                    service.add(mode, displayName: title.isEmpty ? "Nota" : title, mimeType: DossierService.noteMimeType, content: rtf ?? Data())
                }
                noteDraft = nil
                reload()
            } onExportPDF: { title, attributed in
                let pdf = DossierNotePDF.render(title: title, body: attributed)
                let name = (title.isEmpty ? "Nota" : title) + ".pdf"
                service.add(mode, displayName: name, mimeType: "application/pdf", content: pdf)
                noteDraft = nil
                reload()
                toast = "Esportato nel dossier come PDF"
            } onCancel: { noteDraft = nil }
        }
        .alert(codeAlert == .decoy ? "Imposta codice esca" : "Imposta codice principale",
               isPresented: .init(get: { codeAlert != nil }, set: { if !$0 { codeAlert = nil; codeText = "" } }),
               presenting: codeAlert) { alert in
            SecureField("Codice segreto (vuoto per rimuovere)", text: $codeText)
            Button("Salva") {
                let entered = codeText
                service.setCode(alert == .real ? .real : .decoy, code: entered.isEmpty ? nil : entered)
                // Mint/re-wrap the portable master key so the real vault opens with this code on any device.
                if alert == .real, !entered.isEmpty {
                    service.setCodeKey(code: entered, userID: userID)
                }
                toast = entered.isEmpty ? "Codice rimosso" : "Codice impostato"
                codeText = ""
            }
            Button("Annulla", role: .cancel) { codeText = "" }
        }
        .alert("Chiave di recupero", isPresented: .init(get: { recoveryKey != nil }, set: { if !$0 { recoveryKey = nil } })) {
            Button("OK") { recoveryKey = nil }
        } message: {
            Text("Annota questa chiave e conservala offline. Digitandola nella ricerca chat riapri il dossier.\n\n\(recoveryKey ?? "")")
        }
        .alert("Rinomina", isPresented: .init(get: { renameEntry != nil }, set: { if !$0 { renameEntry = nil } }), presenting: renameEntry) { entry in
            TextField("Nome", text: $renameText)
            Button("Salva") {
                if !renameText.isEmpty { service.rename(mode, id: entry.id, displayName: renameText) }
                reload()
            }
            Button("Annulla", role: .cancel) { }
        }
        .alert("Eliminare questo file?", isPresented: .init(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { entry in
            Button("Elimina", role: .destructive) {
                service.delete(mode, id: entry.id)
                reload()
            }
            Button("Annulla", role: .cancel) { }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.compound.bodyMD)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.compound.bgSubtleSecondary, in: Capsule())
                    .padding(.bottom, 40)
                    .task { try? await Task.sleep(for: .seconds(2)); self.toast = nil }
            }
        }
    }

    @ViewBuilder private var content: some View {
        if !authenticated {
            VStack(spacing: 16) {
                CompoundIcon(\.lockSolid, size: .custom(48), relativeTo: .title)
                    .foregroundStyle(.compound.iconSecondary)
                Button("Sblocca") { Task { await authenticate() } }
                    .buttonStyle(.compound(.primary))
                    .fixedSize()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
        } else if entries.isEmpty {
            VStack(spacing: 16) {
                CompoundIcon(\.lockSolid, size: .custom(48), relativeTo: .title)
                    .foregroundStyle(.compound.iconSecondary)
                Text("Qui compariranno i tuoi file riservati.")
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
        } else if isListView {
            List {
                ForEach(entries) { entry in
                    entryRow(entry)
                }
            }
            .listStyle(.plain)
            .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(entries) { entry in
                        entryCell(entry)
                    }
                }
                .padding(8)
            }
            .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
        }
    }

    private func entryRow(_ entry: DossierEntry) -> some View {
        Button { openEntry(entry) } label: {
            HStack(spacing: 12) {
                DossierEntryThumbnail(entry: entry, mode: mode, size: 40)
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                Text(entry.displayName)
                    .font(.compound.bodyLG)
                    .foregroundStyle(.compound.textPrimary)
                    .lineLimit(1)
                Spacer()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.compound.bgCanvasDefault)
        .contextMenu {
            Button("Rinomina", systemImage: "pencil") { renameText = entry.displayName; renameEntry = entry }
            Button("Condividi", systemImage: "square.and.arrow.up") { shareEntry(entry) }
            Button("Elimina", systemImage: "trash") { pendingDelete = entry }
        }
    }

    private func entryCell(_ entry: DossierEntry) -> some View {
        Button {
            openEntry(entry)
        } label: {
            DossierEntryCell(entry: entry, mode: mode)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Rinomina", systemImage: "pencil") { renameText = entry.displayName; renameEntry = entry }
            Button("Condividi", systemImage: "square.and.arrow.up") { shareEntry(entry) }
            Button("Elimina", systemImage: "trash") { pendingDelete = entry }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Chiudi") { onClose() }
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                isListView.toggle()
            } label: {
                Image(systemName: isListView ? "square.grid.2x2" : "list.bullet")
            }
            .accessibilityLabel(isListView ? "Vista griglia" : "Vista elenco")
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button("Aggiungi foto", systemImage: "photo") { showPhotosPicker = true }
                Button("Aggiungi file", systemImage: "doc") { showFileImporter = true }
                Button("Nuova nota", systemImage: "square.and.pencil") { noteDraft = NoteDraft(id: nil, title: "", rtf: nil) }
                if mode == .real {
                    Divider()
                    Button("Imposta codice principale") { codeText = ""; codeAlert = .real }
                    Button("Imposta codice esca") { codeText = ""; codeAlert = .decoy }
                    Button("Chiave di recupero") {
                        let key = service.generateRecoveryKey()
                        // Wrap the master key with the recovery-derived key too, so it opens the vault on a new device.
                        service.setRecoveryKeyWrap(key, userID: userID)
                        recoveryKey = key
                    }
                }
            } label: {
                CompoundIcon(\.plus)
            }
        }
    }


    // MARK: - Actions

    private func authenticate() async {
        guard !authenticated else { return }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            authenticated = true // No passcode/biometrics set — nothing to gate against.
            reload()
            return
        }
        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Sblocca il tuo dossier riservato")
            authenticated = success
            if success { reload() }
        } catch {
            authenticated = false
        }
    }

    private func reload() {
        entries = service.list(mode)
    }

    /// Plaintext is only ever written under this folder, wiped when the dossier closes or backgrounds.
    private var decryptedTempDirectory: URL {
        let url = FileManager.default.temporaryDirectory.appending(component: "Dossier-open")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func decryptedTempURL(for entry: DossierEntry) -> URL {
        let safeName = entry.displayName.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "_")
        return decryptedTempDirectory.appending(component: safeName.isEmpty ? entry.id : safeName)
    }

    private func wipeDecryptedTemp() {
        try? FileManager.default.removeItem(at: decryptedTempDirectory)
    }

    private func openEntry(_ entry: DossierEntry) {
        guard let data = service.decrypt(mode, id: entry.id) else { return }
        if entry.mimeType == DossierService.noteMimeType {
            noteDraft = NoteDraft(id: entry.id, title: entry.displayName, rtf: data)
            return
        }
        let url = decryptedTempURL(for: entry)
        try? data.write(to: url)
        previewURL = url
    }

    private func shareEntry(_ entry: DossierEntry) {
        guard let data = service.decrypt(mode, id: entry.id) else { return }
        let url = decryptedTempURL(for: entry)
        try? data.write(to: url)
        let picker = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        scene?.keyWindow?.rootViewController?.present(picker, animated: true)
    }

    private func importPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self) {
                let name = "Foto-\(Int(Date().timeIntervalSince1970)).jpg"
                service.add(mode, displayName: name, mimeType: "image/jpeg", content: data)
                reload()
            }
            photosPickerItem = nil
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        guard case let .success(url) = result else { return }
        let needsStop = url.startAccessingSecurityScopedResource()
        defer { if needsStop { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        service.add(mode, displayName: url.lastPathComponent, mimeType: mime, content: data)
        reload()
    }

    private enum CodeAlert: String, Identifiable {
        case real, decoy
        var id: String { rawValue }
    }
}

/// Async-loaded, downsampled thumbnail for an entry (image preview, or a doc/note icon otherwise).
/// Shared by the grid cell and the list row so neither decrypts full-res images inside the body.
private struct DossierEntryThumbnail: View {
    let entry: DossierEntry
    let mode: DossierMode
    var size: CGFloat = 100

    @State private var thumbnail: UIImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable().aspectRatio(1, contentMode: .fill)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .frame(height: size).clipped()
            } else {
                Rectangle().fill(.compound.bgSubtlePrimary).frame(height: size)
                    .overlay {
                        CompoundIcon(entry.mimeType == DossierService.noteMimeType ? \.edit : \.document,
                                     size: size > 60 ? .medium : .small, relativeTo: .body)
                            .foregroundStyle(.compound.iconSecondary)
                    }
            }
        }
        .task(id: entry.id) {
            guard entry.mimeType.hasPrefix("image/"), thumbnail == nil,
                  let data = DossierService.shared.decrypt(mode, id: entry.id) else { return }
            thumbnail = await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 200, height: 200)) ?? UIImage(data: data)
        }
    }
}

/// A single grid cell. Decrypts and downsamples its thumbnail off the main thread once (not on every
/// layout pass), avoiding the jank/OOM of decrypting full-resolution images inside the grid body.
private struct DossierEntryCell: View {
    let entry: DossierEntry
    let mode: DossierMode

    @State private var thumbnail: UIImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable().aspectRatio(1, contentMode: .fill)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .frame(height: 100).clipped()
            } else {
                Rectangle().fill(.compound.bgSubtlePrimary).frame(height: 100)
                    .overlay {
                        CompoundIcon(entry.mimeType == DossierService.noteMimeType ? \.edit : \.document, size: .medium, relativeTo: .body)
                            .foregroundStyle(.compound.iconSecondary)
                    }
            }
            Text(entry.displayName)
                .font(.compound.bodyXS).foregroundStyle(.white).lineLimit(1)
                .padding(4).frame(maxWidth: .infinity, alignment: .leading)
                .background(.black.opacity(0.5))
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .task(id: entry.id) {
            // Load once per cell (cached in @State) instead of decrypting full-res on every layout pass.
            guard entry.mimeType.hasPrefix("image/"), thumbnail == nil,
                  let data = DossierService.shared.decrypt(mode, id: entry.id) else { return }
            thumbnail = await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 200, height: 200)) ?? UIImage(data: data)
        }
    }
}
