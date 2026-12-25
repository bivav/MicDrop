import DictationCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings = UserDefaults.appGroup.map(AppSettings.load(from:)) ?? AppSettings()

    @Environment(\.scenePhase) private var scenePhase

    private var levelIndex: Binding<Double> {
        Binding(get: { Double(CleanupLevel.allCases.firstIndex(of: settings.cleanupLevel) ?? 1) },
                set: { settings.cleanupLevel = CleanupLevel.allCases[min(2, max(0, Int($0.rounded())))] })
    }

    /// The keyboard can change the level while the app is open, so always re-read from the App Group.
    private func reload() {
        guard let defaults = UserDefaults.appGroup else { return }
        let fresh = AppSettings.load(from: defaults)
        if fresh != settings { settings = fresh }
    }

    @State private var learnedCount = 0
    @State private var confirmsClear = false

    private func reloadLearned() { learnedCount = (try? LearnedWordsStore.shared()?.load().count) ?? 0 }

    @State private var hasClips = false
    @State private var confirmsClearClips = false

    private func reloadClips() { hasClips = ClipboardStore.shared()?.list().recent.isEmpty == false }

    private static let lengths = [30, 60, 120, 300]

    var body: some View {
        NavigationStack {
            Form {
                Section(Strings.Settings.cleanup) {
                    VStack(alignment: .leading, spacing: 6) {
                        Slider(value: levelIndex, in: 0...2, step: 1)
                            .opacity(settings.hasCustomPrompt ? 0.4 : 1)
                        HStack {
                            ForEach(CleanupLevel.allCases, id: \.self) { level in
                                Text(level.title)
                                    .font(.caption)
                                    .fontWeight(level == settings.cleanupLevel ? .semibold : .regular)
                                    .foregroundStyle(level == settings.cleanupLevel ? Color.primary : Color.secondary)
                                if level != CleanupLevel.allCases.last { Spacer() }
                            }
                        }
                        Text(settings.cleanupLevel.summary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if settings.hasCustomPrompt {
                            Text(Strings.Settings.customIsOn)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Text(Strings.Settings.rawHint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    DisclosureGroup(Strings.Settings.customPrompt) {
                        TextEditor(text: $settings.customCleanupPrompt)
                            .frame(minHeight: 200)
                            .scrollContentBackground(.hidden)
                        Text(Strings.Settings.customPromptHint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button(Strings.Settings.clear) { settings.customCleanupPrompt = "" }
                    }
                }
                .themedCard()
                Section(Strings.Settings.maxLength) {
                    Picker(Strings.Settings.length, selection: $settings.maxRecordingSeconds) {
                        ForEach(Self.lengths, id: \.self) { Text(Strings.Settings.seconds(count: $0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .themedCard()
                Section(Strings.Settings.swipe) {
                    Toggle(isOn: $settings.swipeTyping) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Strings.Settings.swipeSwitch)
                            Text(Strings.Settings.swipeHint)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(AppTheme.switchOn)
                }
                .themedCard()
                Section(Strings.Settings.clipboard) {
                    Toggle(isOn: $settings.keepsClipboard) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Strings.Settings.clipboardSwitch)
                            Text(Strings.Settings.clipboardHint(count: ClipList.maxRecent))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(AppTheme.switchOn)
                    Button(Strings.Settings.clearClipboard, role: .destructive) { confirmsClearClips = true }
                        .disabled(!hasClips)
                        .confirmationDialog(Strings.Clipboard.clearQuestion, isPresented: $confirmsClearClips,
                                            titleVisibility: .visible) {
                            Button(Strings.Clipboard.clear, role: .destructive) {
                                try? ClipboardStore.shared()?.change { $0.clear() }
                                reloadClips()
                            }
                        }
                }
                .themedCard()
                Section(Strings.Settings.suggestions) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(learnedCount == 1 ? Strings.Settings.oneWordLearned : Strings.Settings.wordsLearned(count: learnedCount))
                        Text(Strings.Settings.learnedHint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button(Strings.Settings.clearLearned, role: .destructive) { confirmsClear = true }
                        .disabled(learnedCount == 0)
                        .confirmationDialog(Strings.Settings.clearLearnedQuestion, isPresented: $confirmsClear,
                                            titleVisibility: .visible) {
                            Button(Strings.Settings.clearLearned, role: .destructive) {
                                try? LearnedWordsStore.shared()?.clear()
                                reloadLearned()
                            }
                        }
                }
                .themedCard()
                Section(Strings.Settings.key) {
                    NavigationLink(Strings.Settings.manageKey) { APIKeyView().navigationTitle(Strings.KeyEntry.title) }
                }
                .themedCard()
            }
            .themedBackground()
            .navigationTitle(Strings.Settings.title)
            .onAppear { reload(); reloadLearned(); reloadClips() }
            .onChange(of: scenePhase) { _, phase in if phase == .active { reload(); reloadLearned(); reloadClips() } }
            .onChange(of: settings) { _, new in
                if let defaults = UserDefaults.appGroup { new.save(to: defaults) }
            }
        }
    }
}
