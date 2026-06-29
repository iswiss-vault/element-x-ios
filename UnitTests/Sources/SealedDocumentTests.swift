//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct SealedDocumentTests {
    let filename = "secret.pdf"
    let mimeType = "application/pdf"
    let content = Data("Top secret iSwiss Vault document — €42, ☕️, 🔐".utf8)
    let passphrase = "correct horse battery staple"

    @Test
    func roundTrip() throws {
        let container = try SealedDocument.sealFile(filename: filename, mimeType: mimeType, content: content, passphrase: passphrase)

        let result = SealedDocument.openFile(container: container, passphrase: passphrase)
        let opened = try #require(try result.get())

        #expect(opened.filename == filename)
        #expect(opened.mimeType == mimeType)
        #expect(opened.content == content)
    }

    @Test
    func wrongPassphraseFails() throws {
        let container = try SealedDocument.sealFile(filename: filename, mimeType: mimeType, content: content, passphrase: passphrase)

        let result = SealedDocument.openFile(container: container, passphrase: "wrong passphrase")

        #expect(result == .failure(.wrongPassphrase))
    }

    @Test
    func containerMatchesTheWireFormat() throws {
        let container = try SealedDocument.sealFile(filename: filename, mimeType: mimeType, content: content, passphrase: passphrase)

        // Magic "VSEAL" + version 1.
        #expect(Array(container.prefix(5)) == Array("VSEAL".utf8))
        #expect(container[5] == 1)
        // Argon2 parameters embedded big-endian: iterations (3), memory KiB (65536), parallelism (1).
        #expect(container.subdata(in: 6..<10) == Data([0, 0, 0, 3]))
        #expect(container.subdata(in: 10..<14) == Data([0x00, 0x01, 0x00, 0x00])) // 65536 = 0x00010000, big-endian
        #expect(container[14] == 1)

        // header(43) + payload(2 + name + 2 + mime + content) + GCM tag(16)
        let payloadLength = 2 + filename.utf8.count + 2 + mimeType.utf8.count + content.count
        #expect(container.count == 43 + payloadLength + 16)
    }

    @Test
    func corruptedContainerFails() {
        #expect(SealedDocument.openFile(container: Data([0x00, 0x01, 0x02]), passphrase: passphrase) == .failure(.corrupted))
        #expect(SealedDocument.openFile(container: Data("NOTSEALED".utf8), passphrase: passphrase) == .failure(.corrupted))
    }

    @Test
    func recognisesSealedAttachments() {
        #expect(SealedDocument.isSealed(mimeType: "application/vnd.iswiss.vault-sealed", fileExtension: nil))
        #expect(SealedDocument.isSealed(mimeType: nil, fileExtension: "vault"))
        #expect(SealedDocument.isSealed(mimeType: nil, fileExtension: "VAULT"))
        #expect(!SealedDocument.isSealed(mimeType: "application/pdf", fileExtension: "pdf"))
    }
}
