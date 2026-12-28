import DictationCore
import SwiftUI

/// One page. Everything is changed right where it is.
struct SettingsView: View {
    private enum Kept: String, CaseIterable, Identifiable { case history, words; var id: Self { self } }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var settings = AppSettings.current
    @State private var asksForKey: Bool
    @State private var asksToDeleteKey = false
    @State private var clearing: Kept?
    @State private var showsNames: Bool
    @State private var isNaming = false
    @FocusState private var isWriting: Bool

    private static let lengths = [30, 60, 120, 300]

    /// `asksForKey` and `showsNames` are for pictures.
    init(asksForKey: Bool = false, showsNames: Bool = false) {
        _asksForKey = State(initialValue: asksForKey)
        _showsNames = State(initialValue: showsNames)
    }

    var body: some View {
        NavigationStack {
            List {
                Section { key } footer: { keyHint }
                Section {
                    Picker(Strings.Settings.writesIn, selection: $settings.writesIn) {
                        Text(Strings.Settings.spokenLanguage).tag(WritingLanguage?.none)
                        Divider()
                        ForEach(WritingLanguage.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                    }
                    .tint(.secondary)
                    Toggle(Strings.Settings.liveRawSwitch, isOn: $settings.typesRawLive).disabled(settings.writesIn != nil)
                    Picker(Strings.Settings.longest, selection: $settings.maxRecordingSeconds) {
                        ForEach(Self.lengths, id: \.self) { Text(Self.name(of: $0)).tag($0) }
                    }
                    .tint(.secondary)
                    ownWords
                    names
                } footer: {
                    Text(Strings.Settings.speakingHint)
                }
                Section {
                    Toggle(Strings.Settings.swipeSwitch, isOn: $settings.swipeTyping)
                    Toggle(Strings.History.keep, isOn: $settings.keepsHistory)
                } footer: {
                    Text(Strings.Settings.keepingHint)
                }
                Section {
                    ForEach(Kept.allCases) { what in
                        Button(title(what), role: .destructive) { clearing = what }
                            .confirmationDialog(question(what), isPresented: Binding { clearing == what } set: { if !$0 { clearing = nil } },
                                                titleVisibility: .visible) {
                                Button(Strings.Settings.clear, role: .destructive) { clear(what) }
                            }
                    }
                } footer: {
                    Text(Strings.Settings.bottom(version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                }
            }
            .toggleStyle(SwitchToggleStyle(tint: .green)) // not in shared/design: as iOS shows it
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Strings.Settings.title)
            .toolbar {
                if isWriting || isNaming {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm) { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    }
                }
            }
        }
        .animation(.app, value: model.keyIsSaved)
        .asksForKey($asksForKey, model)
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { _, phase in if phase == .active { reload() } }
        .onChange(of: isWriting || isNaming) { if !$1 { reload() } } // the keyboard may have changed the language
        .onChange(of: settings) { save(from: $0, to: $1) }
    }

    // MARK: - The key

    @ViewBuilder private var key: some View {
        if model.keyIsSaved {
            LabeledContent(Strings.Settings.key) {
                if model.isCheckingKey {
                    ProgressView()
                } else {
                    Menu {
                        Button(Strings.KeyEntry.replace, line: .refreshCw) { asksForKey = true }.tint(.primary)
                        DeleteButton(title: Strings.KeyEntry.delete) { asksToDeleteKey = true }
                    } label: { // as the system's own pickers look in a list
                        HStack(spacing: 6) {
                            Text(model.maskedKey ?? "")
                            ScaledIcon(.chevronsUpDown)
                        }
                    }
                    .tint(.secondary)
                    .confirmationDialog(Strings.KeyEntry.deleteQuestion, isPresented: $asksToDeleteKey, titleVisibility: .visible) {
                        Button(Strings.KeyEntry.delete, role: .destructive) { model.deleteKey() }
                    }
                }
            }
        } else {
            Button(Strings.Setup.addKey) { asksForKey = true }.fontWeight(.medium)
        }
    }

    private var keyHint: some View {
        Text(model.isCheckingKey ? Strings.KeyEntry.checking : model.keyMessage ?? Strings.Setup.keyText)
            .foregroundStyle(model.keyIsWrong && !model.isCheckingKey ? AnyShapeStyle(.red) : AnyShapeStyle(.foreground)) // not in shared/design: as iOS shows it
    }

    // MARK: - How it is written

    /// The user's own words, below what they are for: that stays clear once something is written.
    private var ownWords: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Strings.Settings.ownWords)
            TextField(Strings.Settings.ownWordsHint, text: $settings.customCleanupPrompt, axis: .vertical)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1...10)
                .focused($isWriting)
        }
        .contentShape(Rectangle())
        .onTapGesture { isWriting = true }
    }

    /// The names it should spell right, in rows that open below this one. The newest is on top, right below the field.
    @ViewBuilder private var names: some View {
        Button { withAnimation(.app) { showsNames.toggle() } } label: {
            LabeledContent(Strings.Settings.names) {
                HStack(spacing: 6) {
                    if !settings.names.isEmpty { Text(settings.names.count, format: .number).contentTransition(.numericText()) }
                    ScaledIcon(.chevronDown).rotationEffect(.degrees(showsNames ? 180 : 0))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Strings.Settings.names)
        .accessibilityValue(Text(settings.names.count, format: .number))
        .accessibilityAddTraits(showsNames ? .isSelected : [])
        if showsNames {
            NameField(isWriting: $isNaming, add: add)
            ForEach(settings.names, id: \.self) { name in
                Text(name)
                    .swipeActions(edge: .trailing) { delete(name).labelStyle(.iconOnly) }
                    .contextMenu { delete(name) }
            }
        }
    }

    private func delete(_ name: String) -> some View {
        DeleteButton(title: Strings.Settings.deleteName) { withAnimation(.app) { settings.names.removeAll { $0 == name } } }
    }

    /// Answers with those that there is no room for.
    private func add(_ typed: String) -> String {
        let all = SpokenNames.adding(typed, to: settings.names)
        if all != settings.names { withAnimation(.app) { settings.names = all } }
        return SpokenNames.left(of: typed, in: all)
    }

    // MARK: - What is kept

    private func title(_ what: Kept) -> String {
        switch what {
        case .history: Strings.Settings.clearHistory
        case .words: Strings.Settings.clearLearned
        }
    }

    private func question(_ what: Kept) -> String {
        switch what {
        case .history: Strings.History.clearQuestion
        case .words: Strings.Settings.clearLearnedQuestion
        }
    }

    private func clear(_ what: Kept) {
        switch what {
        case .history: model.clearHistory()
        case .words: try? LearnedWordsStore.shared()?.clear()
        }
    }

    private static func name(of seconds: Int) -> String {
        switch seconds {
        case ..<60: Strings.Settings.halfMinute
        case 60: Strings.Settings.oneMinute
        default: Strings.Settings.minutes(count: seconds / 60)
        }
    }

    /// The keyboard changes some of it while the app is open.
    private func reload() {
        let fresh = AppSettings.current
        if fresh != settings { settings = fresh }
    }

    private func save(from old: AppSettings, to new: AppSettings) {
        guard let defaults = UserDefaults.appGroup else { return }
        AppSettings.load(from: defaults).taking(from: old, to: new).save(to: defaults)
    }
}

/// The field for a new name. It stays open after Return, for the next one. SwiftUI's own closes, and the first letters typed after
/// that are lost.
private struct NameField: UIViewRepresentable {
    @Binding var isWriting: Bool
    /// Answers with what there is no room for: that stays in the field.
    let add: (String) -> String

    func makeUIView(context: Context) -> UITextField {
        let field = Field()
        field.placeholder = Strings.Settings.nameField
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.autocapitalizationType = .words
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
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
        var view: NameField
        init(_ view: NameField) { self.view = view }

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
