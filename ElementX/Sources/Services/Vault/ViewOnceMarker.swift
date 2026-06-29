//
// Vault fork — "view once" (ephemeral) media marking, client-to-client convention.
//
// The Rust SDK doesn't let us attach custom fields to typed media content, so a view-once
// photo is tagged by appending an invisible sentinel to its caption. Both sides run Vault:
// the receiver detects the sentinel from the (typed-exposed) caption, treats the message as
// view-once, and strips the sentinel before showing the real caption.
//
// The sentinel is invisible Unicode chosen to be visually absent and extremely unlikely to
// occur naturally: U+2063 INVISIBLE SEPARATOR, U+2060 WORD JOINER, U+2063. Mirrors Vault Android.
//

import Foundation

enum ViewOnceMarker {
    static let sentinel: String = {
        let scalars: [Unicode.Scalar] = [0x2063, 0x2060, 0x2063].compactMap(Unicode.Scalar.init)
        return String(String.UnicodeScalarView(scalars))
    }()

    /// Append the view-once sentinel to `caption` (which may be nil/empty).
    static func mark(_ caption: String?) -> String {
        (caption ?? "") + sentinel
    }

    /// Whether `text` carries the view-once sentinel.
    static func isMarked(_ text: String?) -> Bool {
        text?.contains(sentinel) ?? false
    }

    /// Remove the sentinel so the real caption can be displayed; nil if nothing readable remains.
    static func strip(_ text: String?) -> String? {
        guard let text else { return nil }
        let cleaned = text.replacingOccurrences(of: sentinel, with: "")
        return cleaned.isEmpty ? nil : cleaned
    }
}
