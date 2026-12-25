import Foundation

/// What a press of the shortcut means. Tap: listen until the next press. Hold: listen until it is let go.
struct PressMachine {
    enum Action: Equatable { case none, start, keepListening, finish, drop }
    private enum State: Equatable {
        case idle
        case pressed(since: TimeInterval)
        case locked            // tapped: listening with the key up
        case releasing         // the key is still down, but what it did is over
    }

    /// Letting go sooner than this is a tap.
    static let holdTime: TimeInterval = 0.35
    private var state = State.idle

    var isListening: Bool {
        switch state {
        case .pressed, .locked: true
        case .idle, .releasing: false
        }
    }

    mutating func down(at now: TimeInterval) -> Action {
        switch state {
        case .idle, .releasing: // .releasing: the last key-up never came
            state = .pressed(since: now)
            return .start
        case .locked, .pressed: // .pressed: same, so this press ends it
            state = .releasing
            return .finish
        }
    }

    mutating func up(at now: TimeInterval) -> Action {
        switch state {
        case .pressed(let since) where now - since >= Self.holdTime:
            state = .idle
            return .finish
        case .pressed:
            state = .locked
            return .keepListening
        case .releasing:
            state = .idle
            return .none
        case .idle, .locked:
            return .none
        }
    }

    /// Esc, or listening could not start.
    mutating func cancel() -> Action { end(with: .drop) }
    /// The longest recording is reached.
    mutating func timeUp() -> Action { end(with: .finish) }

    private mutating func end(with action: Action) -> Action {
        switch state {
        case .pressed: state = .releasing
        case .locked: state = .idle
        case .idle, .releasing: return .none
        }
        return action
    }
}
