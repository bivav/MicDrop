import DictationCore
import SwiftUI

/// One page. Everything is changed right where it is, except for the Dictionary, which has a page of its own.
struct SettingsView: View {
    private enum Page { case dictionary }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var settings = AppSettings.current
    @State private var asksForKey: Bool
    @State private var asksToDeleteKey = false
    @State private var asksToClear = false
    @State private var pages: [Page]
    @State private var showsAdvanced: Bool
    /// It would listen by itself, but the user dropped the mic.
    @State private var isDropped = false
    @FocusState private var isWriting: Bool

    /// How often the keyboard has asked for this page.
    private let asked: Int

    private static let lengths = [30, 60, 120, 300]

    /// All but the last are for pictures.
    init(asksForKey: Bool = false, showsDictionary: Bool = false, showsAdvanced: Bool = false, asked: Int = 0) {
        self.asked = asked
        _asksForKey = State(initialValue: asksForKey)
        _pages = State(initialValue: showsDictionary ? [.dictionary] : [])
        _showsAdvanced = State(initialValue: showsAdvanced)
    }

    var body: some View {
        NavigationStack(path: $pages) {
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
                    dictionary
                } footer: {
                    Text(Strings.Settings.speakingHint)
                }
                Section {
                    Toggle(Strings.Settings.swipeSwitch, isOn: $settings.swipeTyping)
                    Toggle(Strings.History.keep, isOn: $settings.keepsHistory)
                } footer: {
                    Text(Strings.Settings.keepingHint)
                }
                Section { advanced } footer: { if showsAdvanced { Text(advancedHint) } }
                Section {
                    Button(Strings.Settings.clearHistory, role: .destructive) { asksToClear = true }
                        .confirmationDialog(Strings.History.clearQuestion, isPresented: $asksToClear, titleVisibility: .visible) {
                            Button(Strings.Settings.clear, role: .destructive) { model.clearHistory() }
                        }
                } footer: {
                    Text(Build.name)
                }
            }
            .toggleStyle(SwitchToggleStyle(tint: .green)) // not in shared/design: as iOS shows it
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Strings.Settings.title)
            .navigationDestination(for: Page.self) { _ in DictionaryView(names: $settings.names) }
            .onChange(of: asked) { pages = [] }
            .toolbar {
                if isWriting {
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
        .onChange(of: isWriting) { if !$1 { reload() } } // the keyboard may have changed the language
        .onChange(of: pages) { if $1.isEmpty { reload() } } // so it may have on the Dictionary's page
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

    private var dictionary: some View {
        NavigationLink(value: Page.dictionary) {
            LabeledContent(Strings.Dictionary.title) {
                if !settings.names.isEmpty { Text(settings.names.count, format: .number) }
            }
        }
        .accessibilityLabel(Strings.Dictionary.title)
        .accessibilityValue(Text(settings.names.count, format: .number))
    }

    /// A row that opens more of them below it.
    private func opening(_ title: String, _ isOpen: Binding<Bool>) -> some View {
        Button { withAnimation(.app) { isOpen.wrappedValue.toggle() } } label: {
            LabeledContent(title) {
                ScaledIcon(.chevronDown).rotationEffect(.degrees(isOpen.wrappedValue ? 180 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOpen.wrappedValue ? .isSelected : [])
    }

    // MARK: - Advanced

    @ViewBuilder private var advanced: some View {
        opening(Strings.Settings.advanced, $showsAdvanced)
        if showsAdvanced {
            Toggle(Strings.Settings.withoutKeysSwitch, isOn: $settings.withoutKeys)
            Toggle(Strings.Settings.byItselfSwitch, isOn: $settings.listensByItself)
            Toggle(Strings.Settings.whistleSwitch, isOn: $settings.whistlePressesReturn)
        }
    }

    private var advancedHint: String {
        Strings.Settings.withoutKeysHint + "\n\n" + (isDropped ? Strings.Settings.droppedHint : Strings.Settings.listeningHint)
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
        isDropped = UserDefaults.appGroup.map(AppSettings.isMicDropped(in:)) == true
    }

    private func save(from old: AppSettings, to new: AppSettings) {
        guard let defaults = UserDefaults.appGroup else { return }
        AppSettings.load(from: defaults).taking(from: old, to: new).save(to: defaults)
        isDropped = AppSettings.isMicDropped(in: defaults)
    }
}
