import DictationCore
import SwiftUI

/// The user's own words, and below them the ones the keyboard learned. Opens from Settings.
struct DictionaryView: View {
    @Binding var names: [String]
    @Environment(\.scenePhase) private var scenePhase
    /// Nil until they are read.
    @State private var learned: [String]?
    @State private var searched: String
    @State private var isWriting = false
    /// What had no room in a full list. The field shows it again when a search took the field away.
    @State private var left = ""
    @State private var changing: Changing?
    /// What is written in the alert.
    @State private var changed = ""
    @State private var asksToClear = false

    private struct Changing { let word: String, isLearned: Bool }

    /// What English has. Mapped, not read.
    private static let english = Bundle.main.url(forResource: "swipe-words", withExtension: "bin").flatMap(SwipeWords.init(contentsOf:))

    /// `searched` is for tests.
    init(names: Binding<[String]>, searched: String = "") {
        _names = names
        _searched = State(initialValue: searched)
    }

    private var words: String { searched.trimmingCharacters(in: .whitespaces) }
    private var isSearching: Bool { !words.isEmpty }
    private func found(_ all: [String]) -> [String] { isSearching ? all.filter { $0.localizedStandardContains(words) } : all }

    var body: some View {
        let yours = found(names), others = found(learned ?? [])
        List {
            if !isSearching || !yours.isEmpty {
                Section {
                    if !isSearching { WordField(isWriting: $isWriting, left: left, add: add) }
                    ForEach(yours, id: \.self, content: own)
                } header: {
                    header(Strings.Dictionary.yours, names.count)
                } footer: {
                    Text(Strings.Dictionary.yoursHint)
                }
            }
            if !isSearching || !others.isEmpty {
                Section {
                    if learned?.isEmpty == true { Text(Strings.Dictionary.nothingLearned).foregroundStyle(.secondary) }
                    ForEach(others, id: \.self, content: known)
                } header: {
                    header(Strings.Dictionary.learned, learned?.count ?? 0)
                } footer: {
                    Text(Strings.Dictionary.learnedHint)
                }
            }
            if !isSearching { Section { clear } }
        }
        .overlay {
            if isSearching, yours.isEmpty, others.isEmpty {
                ContentUnavailableView { Label(Strings.History.nothingFound, line: .searchX, size: Design.Size.iconLarge) }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Strings.Dictionary.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searched, placement: .navigationBarDrawer(displayMode: .always), prompt: Strings.Dictionary.search)
        .autocorrectionDisabled()
        .toolbar {
            if isWriting {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
        }
        .alert(Strings.Dictionary.editTitle, isPresented: Binding { changing != nil } set: { if !$0 { changing = nil } }, presenting: changing) { it in
            // A learned word keeps its capitals for good: none may come from the keyboard.
            TextField(Strings.Dictionary.editField, text: $changed).textInputAutocapitalization(it.isLearned ? .never : .sentences)
            Button(role: .cancel) {}
            Button(Strings.KeyEntry.save) {
                if it.isLearned { correct(it.word, to: changed) } else { withAnimation(.app) { names = SpokenNames.changing(it.word, to: changed, in: names) } }
            }
            .disabled(it.isLearned && LearnedWords.word(changed) == nil)
        } message: { it in
            Text(it.isLearned ? Strings.Dictionary.learnedEditHint : Strings.Dictionary.editHint)
        }
        .task(id: names) { await read() }
        // The keyboard learns while the page is open.
        .onChange(of: isWriting) { if !$1 { Task { await read() } } }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await read() } } }
    }

    private func header(_ title: String, _ count: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            if count > 0 { Text(count, format: .number).monospacedDigit().contentTransition(.numericText()) }
        }
        .accessibilityElement(children: .combine)
    }

    /// A word with a pencil: a tap edits it.
    private func row(_ word: String, edit: @escaping () -> Void) -> some View {
        Button(action: edit) {
            HStack {
                Text(word).frame(maxWidth: .infinity, alignment: .leading)
                ScaledIcon(.pencil).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Strings.Dictionary.edit)
    }

    private func edit(_ word: String, isLearned: Bool) { (changed, changing) = (word, Changing(word: word, isLearned: isLearned)) }

    // MARK: - Your words

    private func own(_ word: String) -> some View {
        row(word) { edit(word, isLearned: false) }
            .swipeActions(edge: .trailing) { delete { names.removeAll { $0 == word } }.labelStyle(.iconOnly) }
            .contextMenu {
                Button(Strings.Dictionary.edit, line: .pencil) { edit(word, isLearned: false) }
                Divider()
                delete { names.removeAll { $0 == word } }
            }
    }

    private func delete(_ act: @escaping @MainActor () -> Void) -> some View {
        DeleteButton(title: Strings.Dictionary.delete) { withAnimation(.app, act) }
    }

    /// Answers with those that there is no room for.
    private func add(_ typed: String) -> String {
        let all = SpokenNames.adding(typed, to: names)
        if all != names { withAnimation(.app) { names = all } }
        left = SpokenNames.left(of: typed, in: all)
        return left
    }

    // MARK: - Learned words

    private func known(_ word: String) -> some View {
        let canAdd = names.count < SpokenNames.most
        let add = Button(Strings.Dictionary.add, line: .plus) { _ = self.add(word) }.disabled(!canAdd)
        return row(word) { edit(word, isLearned: true) }
            .swipeActions(edge: .trailing) {
                Group {
                    delete { forget(word) }
                    add.tint(.blue) // not in shared/design: as iOS shows it
                }
                .labelStyle(.iconOnly)
            }
            .contextMenu {
                Button(Strings.Dictionary.edit, line: .pencil) { edit(word, isLearned: true) }
                add
                Divider()
                delete { forget(word) }
            }
    }

    private func forget(_ word: String) {
        learned?.removeAll { $0 == word }
        Task { await Learned.shared.remove(word); await read() }
    }

    private func correct(_ word: String, to typed: String) {
        Task { await Learned.shared.correct(word, to: typed); await read() }
    }

    private var clear: some View {
        Button(Strings.Dictionary.clear, role: .destructive) { asksToClear = true }
            .confirmationDialog(Strings.Dictionary.clearQuestion, isPresented: $asksToClear, titleVisibility: .visible) {
                Button(Strings.Settings.clear, role: .destructive) {
                    Task { await Learned.shared.clear(); await read() }
                }
            }
    }

    private func read() async {
        guard let english = Self.english else { return }
        let found = await Learned.shared.shown(notIn: english, besides: names)
        guard !Task.isCancelled, found != learned else { return }
        if learned == nil { learned = found } else { withAnimation(.app) { learned = found } }
    }
}

/// The learned words, away from the main thread: there can be thousands. One thing at a time, so that nothing old is written over a
/// change.
private actor Learned {
    static let shared = Learned()
    private let store = LearnedWordsStore.shared()

    /// What is in the user's words may be learned again.
    func shown(notIn english: SwipeWords, besides names: [String]) -> [String] {
        ((try? store?.change { $0.allow(names) }) ?? LearnedWords()).shown(notIn: english, besides: names)
    }

    func remove(_ word: String) { _ = try? store?.change { $0.remove(word) } }
    func correct(_ word: String, to typed: String) { _ = try? store?.change { $0.correct(word, to: typed) } }
    func clear() { try? store?.clear() }
}

/// The field for a new word. It stays open after Return, for the next one. SwiftUI's own closes, and the first letters typed after
/// that are lost.
private struct WordField: UIViewRepresentable {
    @Binding var isWriting: Bool
    /// What is in it at first.
    let left: String
    /// Answers with what there is no room for: that stays in the field.
    let add: (String) -> String

    func makeUIView(context: Context) -> UITextField {
        let field = Field()
        field.placeholder = Strings.Dictionary.field
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.autocapitalizationType = .words
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.text = left
        field.delegate = context.coordinator
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) { context.coordinator.view = self }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    private final class Field: UITextField {
        /// iOS puts a space for every new line, which would make one long name of a list.
        override func paste(_ sender: Any?) {
            guard let list = UIPasteboard.general.string, list.contains(where: \.isNewline) else { return super.paste(sender) }
            insertText(list.split(whereSeparator: \.isNewline).joined(separator: ", "))
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var view: WordField
        init(_ view: WordField) { self.view = view }

        func textFieldDidBeginEditing(_ field: UITextField) { view.isWriting = true }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            if SpokenNames.clean([field.text ?? ""]).isEmpty { field.resignFirstResponder() } else { take(from: field) }
            return false
        }

        func textFieldDidEndEditing(_ field: UITextField) {
            view.isWriting = false
            take(from: field)
        }

        private func take(from field: UITextField) { field.text = view.add(field.text ?? "") }
    }
}
