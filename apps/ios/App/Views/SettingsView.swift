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

    private static let lengths = [30, 60, 120, 300]

    var body: some View {
        NavigationStack {
            Form {
                Section("Cleanup") {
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
                            Text("Your custom prompt is on, so this level isn't used.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    DisclosureGroup("Custom prompt (advanced)") {
                        TextEditor(text: $settings.customCleanupPrompt)
                            .frame(minHeight: 200)
                            .scrollContentBackground(.hidden)
                        Text("Leave empty to use the level above.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Clear") { settings.customCleanupPrompt = "" }
                    }
                }
                .themedCard()
                Section("Max recording length") {
                    Picker("Length", selection: $settings.maxRecordingSeconds) {
                        ForEach(Self.lengths, id: \.self) { Text("\($0) s").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .themedCard()
                Section("Swipe typing") {
                    Toggle(isOn: $settings.swipeTyping) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Swipe to type")
                            Text("Slide across the letters of a word, then lift.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(AppTheme.switchOn)
                }
                .themedCard()
                Section("Word suggestions") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(learnedCount == 1 ? "1 word learned" : "\(learnedCount) words learned")
                        Text("From what you type and dictate with MicDrop. Kept on this iPhone only, never sent to OpenAI.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button("Clear learned words", role: .destructive) { confirmsClear = true }
                        .disabled(learnedCount == 0)
                        .confirmationDialog("Clear every word MicDrop has learned?", isPresented: $confirmsClear,
                                            titleVisibility: .visible) {
                            Button("Clear learned words", role: .destructive) {
                                try? LearnedWordsStore.shared()?.clear()
                                reloadLearned()
                            }
                        }
                }
                .themedCard()
                Section("OpenAI key") {
                    NavigationLink("Manage key") { APIKeyView().navigationTitle("OpenAI key") }
                }
                .themedCard()
            }
            .themedBackground()
            .navigationTitle("Settings")
            .onAppear { reload(); reloadLearned() }
            .onChange(of: scenePhase) { _, phase in if phase == .active { reload(); reloadLearned() } }
            .onChange(of: settings) { _, new in
                if let defaults = UserDefaults.appGroup { new.save(to: defaults) }
            }
        }
    }
}
