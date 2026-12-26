import AVFoundation
import DictationCore
import ServiceManagement
import SwiftUI

@MainActor
final class SetupModel: ObservableObject {
    @Published var keyInput = ""
    @Published var keyNote = ""
    @Published var savedKey: String?
    @Published var micAllowed = false
    @Published var keysAllowed = false
    @Published var startsAtLogin = false
    let secrets: SecretStore
    var onChange: (() -> Void)?

    init(secrets: SecretStore) {
        self.secrets = secrets
        savedKey = (try? secrets.read()).map(APIKeyFormat.masked)
        refresh()
    }

    /// For ./pictures.sh, which has no permissions of its own.
    func pretendReady() { pretends = true; micAllowed = true; keysAllowed = true }
    private var pretends = false

    var isReady: Bool { savedKey != nil && micAllowed && keysAllowed }

    func refresh() {
        guard !pretends else { return }
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let keys = Access.now != .none
        let login = SMAppService.mainApp.status == .enabled
        if mic != micAllowed { micAllowed = mic }
        if keys != keysAllowed { keysAllowed = keys }
        if login != startsAtLogin { startsAtLogin = login }
        onChange?()
    }

    func saveKey() {
        guard let key = APIKeyFormat.normalized(keyInput) else { keyNote = MacText.Setup.wrongFormat; return }
        do { try secrets.write(key) } catch { keyNote = MacText.Setup.cannotSave; return }
        keyInput = ""
        savedKey = APIKeyFormat.masked(key)
        keyNote = MacText.Setup.checking
        onChange?()
        Task {
            do throws(DictationError) {
                try await OpenAIClient(secrets: secrets).validateKey()
                keyNote = MacText.Setup.works
            } catch { keyNote = error.macText }
        }
    }

    func allowMic() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { self.refresh() } }
        } else { Self.openSettings("Privacy_Microphone") }
    }

    func allowKeys() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        Self.openSettings("Privacy_Accessibility")
    }

    func setLogin(_ on: Bool) {
        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch { NSSound.beep() }
        refresh()
    }

    static func openSettings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

/// The three things MicDrop needs, or only the key, to change it.
struct SetupRows: View {
    @ObservedObject var model: SetupModel
    var onlyKey = false
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 14) {
            row(MacText.Setup.key, done: model.savedKey != nil, detail: model.keyNote.isEmpty ? model.savedKey ?? MacText.Setup.keyHint : model.keyNote) {
                HStack(spacing: 8) {
                    SecureField(MacText.Setup.key, text: $model.keyInput, prompt: Text(MacText.Setup.keyField))
                        .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 116).onSubmit(model.saveKey)
                    if !model.keyInput.isEmpty { Button(MacText.Setup.save, action: model.saveKey) }
                }
                .opacity(onlyKey || model.savedKey == nil ? 1 : 0)
            }
            if !onlyKey {
                row(MacText.Setup.microphone, done: model.micAllowed, detail: MacText.Setup.microphoneHint) {
                    if !model.micAllowed { Button(MacText.Setup.allow, action: model.allowMic) }
                }
                if Access.isPerApp {
                    row(MacText.Setup.apps, done: true, detail: MacText.Setup.appsHint) {}
                } else {
                    row(MacText.Setup.accessibility, done: model.keysAllowed, detail: MacText.Setup.accessibilityHint) {
                        if !model.keysAllowed { Button(MacText.Setup.openSettings, action: model.allowKeys) }
                    }
                }
                Text(MacText.Setup.privacy).font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
        .onReceive(tick) { _ in model.refresh() }
    }

    private func row(_ title: String, done: Bool, detail: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                .accessibilityLabel(done ? MacText.Setup.done : MacText.Setup.notDone)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            control()
        }
    }
}

extension DictationError {
    /// What went wrong, in the Mac app's words. The recording is kept after every one of these.
    var macText: String {
        switch self {
        case .missingAPIKey: MacText.Problem.noKey
        case .invalidAPIKey: MacText.Problem.keyRejected
        case .network: MacText.Problem.offline
        case .timeout: MacText.Problem.slow
        case .server, .emptyResponse: MacText.Problem.error
        case .noCredit: MacText.Problem.noCredit
        case .spendLimit: MacText.Problem.spendLimit
        case .busy: MacText.Problem.busy
        case .notAllowed: MacText.Problem.notAllowed
        case .unsupportedPlace: MacText.Problem.unsupportedPlace
        }
    }
}
