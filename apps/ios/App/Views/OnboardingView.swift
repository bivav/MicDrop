import DictationCore
import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var showKeySheet = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image("Logo")
                            .resizable()
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Strings.App.name).font(.title2.weight(.bold))
                            Text(Strings.App.motto)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .themedCard()
                Section {
                    item(Strings.Setup.addKeyboard, hint: Strings.Setup.addKeyboardHint, done: model.keyboardEnabled) {
                        openSettings()
                    }
                    item(Strings.Setup.fullAccess, hint: Strings.Setup.fullAccessHint, done: model.fullAccess) {
                        openSettings()
                    }
                    item(Strings.Setup.microphone,
                         hint: model.micDenied ? Strings.Setup.microphoneOff : nil,
                         done: model.micGranted) {
                        if model.micDenied { openSettings() } else { Task { await model.requestMic() } }
                    }
                    item(Strings.Setup.key, hint: model.maskedKey, done: model.keyIsSaved) {
                        showKeySheet = true
                    }
                }
                .themedCard()
                Section {
                    Text(Strings.Setup.privacy)
                    Text(Strings.Setup.tip)
                        .foregroundStyle(.secondary)
                }
                .themedCard()
            }
            .themedBackground()
            .navigationTitle(Strings.Setup.title)
            .sheet(isPresented: $showKeySheet, onDismiss: { model.refreshKey() }) {
                NavigationStack { APIKeyView().navigationTitle(Strings.KeyEntry.title).navigationBarTitleDisplayMode(.inline) }
                    .tint(AppTheme.accent)
                    .environment(model)
                    .privacyBlur()
            }
        }
    }

    private func item(_ title: String, hint: String?, done: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? AppTheme.accent : .secondary)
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
