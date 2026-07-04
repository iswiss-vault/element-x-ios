//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import CoreText
import SwiftUI
import UIKit

/// A dossier note being created or edited (id == nil means new). Content is rich text stored as RTF.
struct NoteDraft: Identifiable, Equatable {
    let id: String?
    let title: String
    let rtf: Data?
    var identity: String { id ?? "new" }

    static func == (lhs: NoteDraft, rhs: NoteDraft) -> Bool { lhs.identity == rhs.identity }
}

/// Drives the underlying UITextView so the toolbar can toggle formatting on the current selection —
/// a faithful port of the Android WYSIWYG note editor (bold / italic / underline / strikethrough /
/// bullet & numbered lists / text size).
final class RichTextController: ObservableObject {
    let textView = UITextView()

    func load(rtf: Data?, fontSize: CGFloat) {
        if let rtf, let attributed = try? NSAttributedString(data: rtf, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) {
            textView.attributedText = attributed
        } else {
            textView.attributedText = NSAttributedString(string: "", attributes: [.font: UIFont.systemFont(ofSize: fontSize)])
        }
        textView.font = UIFont.systemFont(ofSize: fontSize)
    }

    var rtfData: Data? {
        let range = NSRange(location: 0, length: textView.textStorage.length)
        return try? textView.textStorage.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    var attributed: NSAttributedString { textView.attributedText }

    func toggleTrait(_ trait: UIFontDescriptor.SymbolicTraits) {
        applyFont { font in
            var traits = font.fontDescriptor.symbolicTraits
            if traits.contains(trait) { traits.remove(trait) } else { traits.insert(trait) }
            let descriptor = font.fontDescriptor.withSymbolicTraits(traits) ?? font.fontDescriptor
            return UIFont(descriptor: descriptor, size: font.pointSize)
        }
    }

    func toggleUnderline() { toggleAttribute(.underlineStyle) }
    func toggleStrikethrough() { toggleAttribute(.strikethroughStyle) }

    func setFontSize(_ size: CGFloat) {
        let range = fullRange
        textView.textStorage.enumerateAttribute(.font, in: range, options: []) { value, subrange, _ in
            let font = value as? UIFont ?? UIFont.systemFont(ofSize: size)
            let descriptor = font.fontDescriptor
            textView.textStorage.addAttribute(.font, value: UIFont(descriptor: descriptor, size: size), range: subrange)
        }
        var typing = textView.typingAttributes
        typing[.font] = UIFont.systemFont(ofSize: size)
        textView.typingAttributes = typing
    }

    func toggleList(ordered: Bool) {
        let nsText = textView.textStorage.string as NSString
        let lineRange = nsText.lineRange(for: textView.selectedRange)
        var index = lineRange.location
        var counter = 1
        while index < NSMaxRange(lineRange) {
            let currentLine = nsText.lineRange(for: NSRange(location: index, length: 0))
            let prefix = ordered ? "\(counter).\t" : "•\t"
            textView.textStorage.insert(NSAttributedString(string: prefix, attributes: textView.typingAttributes), at: currentLine.location)
            counter += 1
            index = NSMaxRange(currentLine) + prefix.count
        }
    }

    private var fullRange: NSRange { NSRange(location: 0, length: textView.textStorage.length) }

    private func applyFont(_ transform: (UIFont) -> UIFont) {
        let range = textView.selectedRange
        guard range.length > 0 else {
            var typing = textView.typingAttributes
            let font = (typing[.font] as? UIFont) ?? UIFont.systemFont(ofSize: 17)
            typing[.font] = transform(font)
            textView.typingAttributes = typing
            return
        }
        textView.textStorage.enumerateAttribute(.font, in: range, options: []) { value, subrange, _ in
            let font = value as? UIFont ?? UIFont.systemFont(ofSize: 17)
            textView.textStorage.addAttribute(.font, value: transform(font), range: subrange)
        }
    }

    private func toggleAttribute(_ key: NSAttributedString.Key) {
        let range = textView.selectedRange
        guard range.length > 0 else {
            var typing = textView.typingAttributes
            let isOn = (typing[key] as? Int ?? 0) != 0
            typing[key] = isOn ? 0 : NSUnderlineStyle.single.rawValue
            textView.typingAttributes = typing
            return
        }
        let existing = textView.textStorage.attribute(key, at: range.location, effectiveRange: nil) as? Int ?? 0
        let newValue = existing == 0 ? NSUnderlineStyle.single.rawValue : 0
        textView.textStorage.addAttribute(key, value: newValue, range: range)
    }
}

private struct RichTextEditorRepresentable: UIViewRepresentable {
    let controller: RichTextController

    func makeUIView(context: Context) -> UITextView {
        let textView = controller.textView
        textView.backgroundColor = .clear
        textView.font = UIFont.systemFont(ofSize: 17)
        textView.textColor = UIColor(Color.compound.textPrimary)
        textView.allowsEditingTextAttributes = true
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) { }
}

/// Full-screen encrypted rich-text note editor with a formatting toolbar and A4 PDF export,
/// matching the Android dossier note editor.
struct DossierNoteEditor: View {
    let draft: NoteDraft
    let onSave: (String, Data?) -> Void
    let onExportPDF: (String, NSAttributedString) -> Void
    let onCancel: () -> Void

    @StateObject private var controller = RichTextController()
    @State private var title: String
    @State private var fontLarge = false

    init(draft: NoteDraft,
         onSave: @escaping (String, Data?) -> Void,
         onExportPDF: @escaping (String, NSAttributedString) -> Void,
         onCancel: @escaping () -> Void) {
        self.draft = draft
        self.onSave = onSave
        self.onExportPDF = onExportPDF
        self.onCancel = onCancel
        _title = State(initialValue: draft.title)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField("Titolo", text: $title)
                    .font(.compound.headingMD)
                    .padding()
                formattingToolbar
                Divider()
                RichTextEditorRepresentable(controller: controller)
                    .padding(.horizontal, 12)
            }
            .background(Color.compound.bgCanvasDefault)
            .navigationTitle("Nota")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { onCancel() } }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        onExportPDF(title, controller.attributed)
                    } label: { Text("PDF").bold() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") { onSave(title, controller.rtfData) }
                }
            }
            .onAppear { controller.load(rtf: draft.rtf, fontSize: 17) }
        }
    }

    private var formattingToolbar: some View {
        HStack(spacing: 4) {
            formatButton("bold") { controller.toggleTrait(.traitBold) }
            formatButton("italic") { controller.toggleTrait(.traitItalic) }
            formatButton("underline") { controller.toggleUnderline() }
            formatButton("strikethrough") { controller.toggleStrikethrough() }
            formatButton("list.bullet") { controller.toggleList(ordered: false) }
            formatButton("list.number") { controller.toggleList(ordered: true) }
            formatButton("textformat.size") {
                fontLarge.toggle()
                controller.setFontSize(fontLarge ? 22 : 17)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func formatButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18))
                .foregroundStyle(.compound.iconPrimary)
                .frame(width: 36, height: 36)
        }
    }
}

/// Renders a rich-text note to an A4 PDF (595×842 @ 72dpi, 40pt margins) with the brand footer,
/// paginated with CoreText — byte-for-byte the Android layout.
enum DossierNotePDF {
    static let footer = "Creato con Vault — l'originale è conservato cifrato sul dispositivo"

    static func render(title: String, body: NSAttributedString) -> Data {
        let pageWidth: CGFloat = 595, pageHeight: CGFloat = 842, margin: CGFloat = 40
        let full = NSMutableAttributedString()
        if !title.isEmpty {
            full.append(NSAttributedString(string: title + "\n\n", attributes: [.font: UIFont.boldSystemFont(ofSize: 22), .foregroundColor: UIColor.black]))
        }
        let mutableBody = NSMutableAttributedString(attributedString: body)
        mutableBody.addAttribute(.foregroundColor, value: UIColor.black, range: NSRange(location: 0, length: mutableBody.length))
        full.append(mutableBody)

        let framesetter = CTFramesetterCreateWithAttributedString(full)
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))
        let footerAttributed = NSAttributedString(string: footer, attributes: [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor.gray])
        let footerLine = CTLineCreateWithAttributedString(footerAttributed)
        let footerWidth = CTLineGetTypographicBounds(footerLine, nil, nil, nil)

        return renderer.pdfData { context in
            var position = 0
            repeat {
                context.beginPage()
                let cg = context.cgContext
                cg.textMatrix = .identity
                cg.translateBy(x: 0, y: pageHeight)
                cg.scaleBy(x: 1, y: -1)

                let textRect = CGRect(x: margin, y: margin, width: pageWidth - margin * 2, height: pageHeight - margin * 2 - 20)
                let path = CGPath(rect: textRect, transform: nil)
                let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: position, length: 0), path, nil)
                CTFrameDraw(frame, cg)

                cg.textPosition = CGPoint(x: (pageWidth - CGFloat(footerWidth)) / 2, y: margin / 2)
                CTLineDraw(footerLine, cg)

                let visible = CTFrameGetVisibleStringRange(frame)
                if visible.length == 0 { break }
                position += visible.length
            } while position < full.length
        }
    }
}
