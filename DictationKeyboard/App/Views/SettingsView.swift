import DictationCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings = UserDefaults.appGroup.map(AppSettings.load(from:)) ?? AppSettings()

    private static let lengths = [30, 60, 120, 300]

    var body: some View {
        NavigationStack {
            Form {
                Section("Cleanup prompt") {
                    TextEditor(text: $settings.cleanupPrompt).frame(minHeight: 200)
                    Button("Reset to default") { settings.cleanupPrompt = CleanupPrompt.default }
                }
                Section("Max recording length") {
                    Picker("Length", selection: $settings.maxRecordingSeconds) {
                        ForEach(Self.lengths, id: \.self) { Text("\($0) s").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("OpenAI key") {
                    NavigationLink("Manage key") { APIKeyView().navigationTitle("OpenAI key") }
                }
            }
            .navigationTitle("Settings")
            .onChange(of: settings) { _, new in
                if let defaults = UserDefaults.appGroup { new.save(to: defaults) }
            }
        }
    }
}
