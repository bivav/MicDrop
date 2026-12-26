import DictationCore
import SwiftUI

/// One page. Everything is changed right where it is.
struct SettingsView: View {
    private enum Kept: String, CaseIterable, Identifiable { case history, clipboard, words; var id: Self { self } }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var settings = AppSettings.current
    @State private var asksForKey: Bool
    @State private var asksToDeleteKey = false
    @State private var clearing: Kept?
    @FocusState private var isWriting: Bool

    private static let lengths = [30, 60, 120, 300]

    /// `asksForKey` is for pictures.
    init(asksForKey: Bool = false) { _asksForKey = State(initialValue: asksForKey) }

    var body: some View {
        NavigationStack {
            List {
                Section { key } footer: { keyHint }
                Section {
                    Picker(Strings.Settings.longest, selection: $settings.maxRecordingSeconds) {
                        ForEach(Self.lengths, id: \.self) { Text(Self.name(of: $0)).tag($0) }
                    }
                    .tint(.secondary)
                } footer: {
                    Text(Strings.Settings.rawHint)
                }
                Section {
                    Toggle(Strings.Settings.liveRawSwitch, isOn: $settings.typesRawLive).tint(.green) // not in shared/design: as iOS shows it
                } footer: {
                    Text(Strings.Settings.liveRawHint)
                }
                Section {
                    Toggle(Strings.Settings.swipeSwitch, isOn: $settings.swipeTyping).tint(.green) // not in shared/design: as iOS shows it
                } footer: {
                    Text(Strings.Settings.swipeHint)
                }
                Section {
                    Toggle(Strings.History.keep, isOn: $settings.keepsHistory).tint(.green) // not in shared/design: as iOS shows it
                } footer: {
                    Text(Strings.Settings.historyHint)
                }
                Section {
                    Toggle(Strings.Settings.clipboardSwitch, isOn: $settings.keepsClipboard).tint(.green) // not in shared/design: as iOS shows it
                } footer: {
                    Text(Strings.Settings.clipboardHint(count: ClipList.maxRecent))
                }
                Section {
                    TextField(Strings.Settings.ownWords, text: $settings.customCleanupPrompt, axis: .vertical)
                        .lineLimit(1...10)
                        .focused($isWriting)
                } footer: {
                    Text(Strings.Settings.ownWordsHint)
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
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Strings.Settings.title)
            .toolbar {
                if isWriting {
                    ToolbarItem(placement: .confirmationAction) { Button(role: .confirm) { isWriting = false } }
                }
            }
        }
        .animation(.app, value: model.keyIsSaved)
        .asksForKey($asksForKey, model)
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { _, phase in if phase == .active { reload() } }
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
                        Button(Strings.KeyEntry.replace, systemImage: "arrow.triangle.2.circlepath") { asksForKey = true }.tint(.primary)
                        DeleteButton(title: Strings.KeyEntry.delete) { asksToDeleteKey = true }
                    } label: { // as the system's own pickers look in a list
                        HStack(spacing: 6) {
                            Text(model.maskedKey ?? "")
                            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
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

    // MARK: - What is kept

    private func title(_ what: Kept) -> String {
        switch what {
        case .history: Strings.Settings.clearHistory
        case .clipboard: Strings.Settings.clearClipboard
        case .words: Strings.Settings.clearLearned
        }
    }

    private func question(_ what: Kept) -> String {
        switch what {
        case .history: Strings.History.clearQuestion
        case .clipboard: Strings.Clipboard.clearQuestion
        case .words: Strings.Settings.clearLearnedQuestion
        }
    }

    private func clear(_ what: Kept) {
        switch what {
        case .history: model.clearHistory()
        case .clipboard: try? ClipboardStore.shared()?.change { $0.clear() }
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
