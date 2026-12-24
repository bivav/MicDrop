import AVFAudio
import DictationCore
import SwiftUI

@main
struct MicDropApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        WebCache.turnOff()
        AppTheme.configureAppearance()
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                OnboardingView()
                    .tabItem { Label(Strings.Setup.title, systemImage: "checklist") }
                HistoryView()
                    .tabItem { Label(Strings.History.title, systemImage: "clock") }
                SettingsView()
                    .tabItem { Label(Strings.Settings.title, systemImage: "gearshape") }
            }
            .tint(AppTheme.accent)
            .environment(model)
            // Privacy: hide content in the app switcher and whenever the app is not active.
            .privacyBlur()
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { model.didBecomeActive() }
            }
        }
    }
}

/// Blurs content whenever the scene is not active (app switcher, backgrounding). Apply inside sheets too.
private struct PrivacyBlur: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    func body(content: Content) -> some View {
        content.blur(radius: scenePhase == .active ? 0 : 24)
    }
}

extension View {
    func privacyBlur() -> some View { modifier(PrivacyBlur()) }
}

/// Shared app state: setup checklist, status.json sync, and History recovery.
@Observable @MainActor
final class AppModel {
    static let keyboardBundleID = (Bundle.main.bundleIdentifier ?? "com.bivav.dictation") + ".keyboard"

    var keyboardEnabled = false
    var fullAccess = false
    var micGranted = false
    var micDenied = false
    var maskedKey: String?
    /// Bumped whenever History may have changed, so views reload.
    var historyRevision = 0
    private var recovering = false
    /// Record ids currently being processed (recovery or manual Retry); each id runs at most once at a time.
    private(set) var inFlight: Set<UUID> = []

    /// Returns false if the id is already being processed.
    func claim(_ id: UUID) -> Bool { inFlight.insert(id).inserted }
    func release(_ id: UUID) { inFlight.remove(id) }

    var keyIsSaved: Bool { maskedKey != nil }

    func didBecomeActive() {
        refresh()
        writeStatus()
        recoverHistory()
    }

    func refresh() {
        let perm = AVAudioApplication.shared.recordPermission
        micGranted = perm == .granted
        micDenied = perm == .denied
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
            for record in pending {
                guard claim(record.id) else { continue }
                _ = await pipeline.process(record.id)
                release(record.id)
            }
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
        // KVC on an undocumented key raises an uncatchable NSException if absent, so guard it.
        let sel = NSSelectorFromString("identifier")
        return UITextInputMode.activeInputModes.contains { mode in
            guard mode.responds(to: sel) else { return false }
            return (mode.value(forKey: "identifier") as? String)?.hasPrefix(keyboardBundleID) == true
        }
    }
}
