import DictationCore
import SwiftUI

/// One dictation, as the card shows it.
struct Entry: Identifiable, Equatable {
    let id: UUID
    let date: Date
    let said: String
    let typed: String
    let failure: String?

    init?(_ record: DictationRecord) {
        said = Dashes.removed(from: record.raw ?? "")
        typed = Dashes.removed(from: record.cleaned ?? "")
        failure = record.status == .transcribeFailed || record.status == .pending && !record.isLeased(at: Date())
            ? record.lastError ?? MacText.Card.notTyped : nil
        guard failure != nil || !said.isEmpty || !typed.isEmpty else { return nil }
        id = record.id
        date = record.createdAt
    }

    /// What was typed, or else what was said.
    var text: String { typed.isEmpty ? said : typed }

    func matches(_ search: String) -> Bool {
        let search = search.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        return search.isEmpty || text.localizedCaseInsensitiveContains(search) || said.localizedCaseInsensitiveContains(search)
    }

    /// "3:28" today, "Thu" this week, "3 Dec" before that.
    func when(_ now: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) {
            let parts = calendar.dateComponents([.hour, .minute], from: date), hour = parts.hour ?? 0
            let twelve = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") == true
            return "\(twelve ? (hour + 11) % 12 + 1 : hour):" + String(format: "%02d", parts.minute ?? 0)
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 99
        return days < 7 ? date.formatted(.dateTime.weekday(.abbreviated)) : date.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// Everything the card shows, and what its buttons do.
@MainActor
final class CardModel: ObservableObject {
    @Published var isOpen = false
    /// It hangs under the menu bar, or stands at the bottom of the screen.
    @Published var hangs = true
    @Published var entries: [Entry] = []
    /// Cleared: the lines are on their way out.
    @Published var leaving = false
    @Published var searching = false
    @Published var search = ""
    @Published var changingKey = false
    /// A password box somewhere keeps every key from us.
    @Published var paused = false
    /// The shortcut is ⌥, ⌘ or ⌃ alone, and MicDrop is allowed for some apps only.
    @Published var unusable = false
    /// The text the last order replaced.
    @Published var replaced: String?

    /// The clipboard, in the place of the settings and what was said.
    @Published var showsClips = false
    @Published var clips = ClipList()
    @Published var clipsAllowed = true
    @Published private(set) var editing: UUID?
    @Published var draft = ""

    /// The names it should spell right, in the place of the settings.
    @Published var showsNames = false
    @Published var names: [String] = []
    @Published var newName = ""

    /// The settings for fun, below a line that opens them. Closed again every time the card closes.
    @Published var showsAdvanced = false

    @Published var picking = false
    @Published var pickNote: String?

    var pick: () -> Void = {}
    var copy: (String) -> Void = { _ in }
    var delete: (UUID) -> Void = { _ in }
    var clear: () -> Void = {}
    var retry: (UUID) -> Void = { _ in }
    var turnOff: () -> Void = {}
    var typeClip: (String) -> Void = { _ in }
    var saveClip: (UUID, String) -> Void = { _, _ in }
    var favourClip: (UUID, Bool) -> Void = { _, _ in }
    var deleteClip: (UUID) -> Void = { _ in }
    var clearClips: () -> Void = {}
    var allowClips: () -> Void = {}
    /// Answers with what couldn't be added.
    var addNames: (String) -> String = { _ in "" }
    var deleteName: (String) -> Void = { _ in }
    /// The search box needs the keyboard.
    var takeKeyboard: () -> Void = {}

    var found: [Entry] { entries.filter { $0.matches(search) } }

    func resetCard() { searching = false; search = ""; changingKey = false; showsClips = false; stopEditing(); addName(); showsNames = false; showsAdvanced = false }

    /// What is in the box, also when the card closes before Return. What couldn't be added stays in it.
    func addName() { newName = newName.isBlank ? "" : addNames(newName) }

    var canSave: Bool { ClipList.isWorthKeeping(draft) }

    func edit(_ clip: DictationCore.Clip) { draft = clip.text; editing = clip.id; takeKeyboard() }

    func saveEdit() {
        guard let editing, canSave else { return }
        saveClip(editing, draft)
        stopEditing()
    }

    func stopEditing() { editing = nil; draft = "" }
}
