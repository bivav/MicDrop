import Foundation

/// Whether iOS asked the user while a copy was read. It tells no app: its question only makes the app inactive until it is answered.
/// So does going to another app, which ends in the background instead.
final class PasteQuestion: @unchecked Sendable {
    /// iOS puts its question up at once. What makes the app inactive later is something else: a copy still on its way from a Mac, or a call.
    private static let asksWithin: Duration = .milliseconds(1500)

    private let changed = NSCondition()
    private var isThere = false
    /// What came first.
    private var wasAnswered: Bool?

    /// `after`: since the reading began.
    func becameInactive(after: Duration) { if after < Self.asksWithin { change { isThere = true } } }
    func becameActive() { end(answered: true) }
    func wentAway() { end(answered: false) }

    /// Waits so many seconds at most to see how it ends. Without an end it counts as one: asking twice is worse.
    func wasAsked(waiting: TimeInterval = 1) -> Bool {
        changed.lock(); defer { changed.unlock() }
        let until = Date(timeIntervalSinceNow: waiting)
        while isThere, wasAnswered == nil, changed.wait(until: until) {}
        return isThere && wasAnswered != false
    }

    private func end(answered: Bool) { change { if isThere, wasAnswered == nil { wasAnswered = answered } } }

    private func change(_ change: () -> Void) {
        changed.lock(); defer { changed.unlock() }
        change()
        changed.broadcast()
    }
}
