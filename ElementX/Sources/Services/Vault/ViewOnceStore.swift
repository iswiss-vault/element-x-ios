//
// Vault fork — per-device record of "view once" media already opened on this device.
//
// When a view-once photo/video is opened we try to redact it, but redacting another user's
// event usually needs a power level the receiver lacks. This store guarantees the local side
// regardless: once an event id is here, that device renders the placeholder as "already viewed"
// and never reopens it, even if the redaction failed. In memory for the session lifetime.
// Mirrors Vault Android.
//

import Combine
import Foundation

@MainActor
final class ViewOnceStore {
    /// Single in-memory store for the session (Element X is single-account at a time).
    static let shared = ViewOnceStore()

    private let subject = CurrentValueSubject<Set<String>, Never>([])

    /// The event ids of the view-once media opened on this device.
    var openedEventIDs: CurrentValuePublisher<Set<String>, Never> {
        subject.asCurrentValuePublisher()
    }

    func isOpened(_ eventID: String) -> Bool {
        subject.value.contains(eventID)
    }

    func markAsOpened(_ eventID: String) {
        subject.send(subject.value.union([eventID]))
    }
}
