import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var showKeySheet = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    item("Add keyboard", hint: "Settings > Keyboards > Add New Keyboard", done: model.keyboardEnabled) {
                        openSettings()
                    }
                    item("Allow Full Access", hint: "Needed for the keyboard to hear you", done: model.fullAccess) {
                        openSettings()
                    }
                    item("Allow microphone", hint: nil, done: model.micGranted) {
                        Task { await model.requestMic() }
                    }
                    item("Add OpenAI key", hint: model.maskedKey, done: model.keyIsSaved) {
                        showKeySheet = true
                    }
                }
                Section {
                    Text("Your audio and text are sent to OpenAI to process.")
                    Text("Tip: create a dedicated OpenAI project key and set a monthly spend limit on it.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Setup")
            .sheet(isPresented: $showKeySheet, onDismiss: { model.refreshKey() }) {
                NavigationStack { APIKeyView().navigationTitle("OpenAI key").navigationBarTitleDisplayMode(.inline) }
            }
        }
    }

    private func item(_ title: String, hint: String?, done: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? .green : .secondary)
                VStack(alignment: .leading) {
                    Text(title).foregroundStyle(.primary)
                    if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}
