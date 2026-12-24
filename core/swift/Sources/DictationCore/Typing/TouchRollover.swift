/// Tracks the key under each finger and decides what each touch commits, like the system keyboard.
///
/// - Release keys (characters, space, return, page keys) commit when their touch lifts, on the key the
///   finger is over at that moment (`move` retargets them).
/// - Rollover: when a new touch begins while a release key is still held down, `flush` commits the earlier
///   one(s) immediately, oldest first, so fast two-thumb typing never drops or reorders characters. A touch
///   committed this way is "spent": lifting it later commits nothing.
/// - Hold keys (shift, backspace) act on press; their release or cancellation only ends the hold.
/// - A cancelled touch commits nothing.
public struct TouchRollover<Touch: Hashable, Key: Equatable> {
    public enum Mode: Sendable { case commitOnRelease, hold }

    public enum Release: Equatable {
        /// Commit this key now.
        case commit(Key)
        /// A hold key was released or cancelled: stop what it does while held.
        case endHold(Key)
        /// Nothing to do (unknown, spent, or cancelled touch).
        case none
    }

    private enum State { case pending, held, spent }
    private struct Entry {
        let touch: Touch
        var key: Key
        var state: State
    }

    /// Live touches, oldest first.
    private var entries: [Entry] = []

    public init() {}

    /// Commits every release key still held down (oldest first) and marks those touches spent.
    /// Call this when a new touch begins, before resolving and acting on the new touch.
    public mutating func flush() -> [Key] {
        var committed: [Key] = []
        for i in entries.indices where entries[i].state == .pending {
            committed.append(entries[i].key)
            entries[i].state = .spent
        }
        return committed
    }

    /// Starts tracking `touch` on `key`. Returns the earlier release keys committed by rollover, oldest first
    /// (empty if `flush` was already called for this touch).
    @discardableResult
    public mutating func begin(_ touch: Touch, on key: Key, mode: Mode) -> [Key] {
        let committed = flush()
        entries.removeAll { $0.touch == touch }
        entries.append(Entry(touch: touch, key: key, state: mode == .hold ? .held : .pending))
        return committed
    }

    /// The finger moved onto `key`: a pending release touch retargets to it. Returns true if the key changed.
    @discardableResult
    public mutating func move(_ touch: Touch, to key: Key) -> Bool {
        guard let i = entries.firstIndex(where: { $0.touch == touch }), entries[i].state == .pending,
              entries[i].key != key else { return false }
        entries[i].key = key
        return true
    }

    /// The touch lifted.
    public mutating func end(_ touch: Touch) -> Release {
        guard let i = entries.firstIndex(where: { $0.touch == touch }) else { return .none }
        let entry = entries.remove(at: i)
        switch entry.state {
        case .pending: return .commit(entry.key)
        case .held: return .endHold(entry.key)
        case .spent: return .none
        }
    }

    /// The system cancelled the touch: never commits; a hold key still ends its hold.
    public mutating func cancel(_ touch: Touch) -> Release {
        guard let i = entries.firstIndex(where: { $0.touch == touch }) else { return .none }
        let entry = entries.remove(at: i)
        return entry.state == .held ? .endHold(entry.key) : .none
    }

    /// Ends every live hold whose key matches (e.g. backspace when another key is pressed) and marks those
    /// touches spent, so their later lift or cancel does nothing. Returns the ended keys, oldest first.
    public mutating func endHolds(where matches: (Key) -> Bool) -> [Key] {
        var ended: [Key] = []
        for i in entries.indices where entries[i].state == .held && matches(entries[i].key) {
            ended.append(entries[i].key)
            entries[i].state = .spent
        }
        return ended
    }

    /// True while `touch` is a live hold (not released, cancelled or ended by `endHolds`).
    public func isHeld(_ touch: Touch) -> Bool {
        entries.contains { $0.touch == touch && $0.state == .held }
    }

    /// Cancels every touch; returns the hold keys whose hold must end.
    public mutating func cancelAll() -> [Key] {
        let held = entries.filter { $0.state == .held }.map(\.key)
        entries.removeAll()
        return held
    }

    /// True while `touch` is a release touch that will commit on lift.
    public func isPending(_ touch: Touch) -> Bool {
        entries.contains { $0.touch == touch && $0.state == .pending }
    }

    /// Keys that should look pressed (pending and held touches; spent ones no longer do).
    public var pressedKeys: [Key] { entries.filter { $0.state != .spent }.map(\.key) }

    /// The newest release key still held down, if any (shown in the character popup).
    public var pendingKey: Key? { entries.last { $0.state == .pending }?.key }
}
