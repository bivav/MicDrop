import AVFAudio
import DictationCore
import SwiftUI

@main
struct DictationApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TabView {
                OnboardingView()
                    .tabItem { Label("Setup", systemImage: "checklist") }
                HistoryView()
                    .tabItem { Label("History", systemImage: "clock") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
            }
            .environment(model)
            // Privacy: hide content in the app switcher and whenever the app is not active.
            .blur(radius: scenePhase == .active ? 0 : 24)
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { model.didBecomeActive() }
            }
        }
    }
}

/// Shared app state: setup checklist, status.json sync, and History recovery.
@Observable @MainActor
final class AppModel {
    static let keyboardBundleID = "com.bivav.dictation.keyboard"

    var keyboardEnabled = false
    var fullAccess = false
    var micGranted = false
    var maskedKey: String?
    /// Bumped whenever History may have changed, so views reload.
    var historyRevision = 0
    private var recovering = false

    var keyIsSaved: Bool { maskedKey != nil }

    func didBecomeActive() {
        refresh()
        writeStatus()
        recoverHistory()
    }

    func refresh() {
        micGranted = AVAudioApplication.shared.recordPermission == .granted
        keyboardEnabled = Self.isKeyboardEnabled()
        let status = Self.groupDirectory().map { SetupStatus.read(from: $0) }
        fullAccess = status?.fullAccess == true
        refreshKey()
    }

    func refreshKey() {
        if let key = try? KeychainStore.shared().read() { maskedKey = APIKeyFormat.masked(key) } else { maskedKey = nil }
    }

    func requestMic() async {
        _ = await AVAudioApplication.requestRecordPermission()
        refresh()
        writeStatus()
    }

    private func writeStatus() {
        guard let dir = Self.groupDirectory() else { return }
        try? SetupStatus(micGranted: micGranted).merged(into: dir)
    }

    /// Prunes History, then runs every recoverable record through the pipeline one at a time.
    private func recoverHistory() {
        guard !recovering, let history = HistoryStore.shared() else { return }
        recovering = true
        try? history.prune(now: Date())
        let pending = history.recoverable(now: Date())
        guard !pending.isEmpty else { recovering = false; historyRevision += 1; return }
        let settings = UserDefaults.appGroup.map(AppSettings.load(from:)) ?? AppSettings()
        let pipeline = DictationPipeline(client: OpenAIClient(secrets: KeychainStore.shared()),
                                         history: history, settings: settings)
        Task {
            for record in pending { _ = await pipeline.process(record.id) }
            recovering = false
            historyRevision += 1
        }
    }

    static func groupDirectory() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID)
    }

    /// activeInputModes rarely lists third-party keyboards, so check the AppleKeyboards default first.
    static func isKeyboardEnabled() -> Bool {
        if let list = UserDefaults.standard.object(forKey: "AppleKeyboards") as? [String],
           list.contains(where: { $0.hasPrefix(keyboardBundleID) }) { return true }
        return UITextInputMode.activeInputModes.contains { ($0.value(forKey: "identifier") as? String)?.hasPrefix(keyboardBundleID) == true }
    }
}
