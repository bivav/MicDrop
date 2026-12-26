import AVFAudio
import DictationCore
import SwiftUI

@main
struct MicDropApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() { WebCache.turnOff() }

    var body: some Scene {
        WindowGroup {
            RootView()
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

/// Three flat pages in the system's own tab bar. Nothing on them opens another page.
struct RootView: View {
    var body: some View {
        TabView {
            Tab(Strings.Home.title, systemImage: "house.fill") { HomeView() }
            Tab(Strings.History.title, systemImage: "clock.fill") { HistoryView() }
            Tab(Strings.Settings.title, systemImage: "gearshape.fill") { SettingsView() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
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
    /// Newest first.
    private(set) var records: [DictationRecord] = []
    private var recovering = false
    /// Record ids currently being processed (recovery or manual Retry); each id runs at most once at a time.
    private(set) var inFlight: Set<UUID> = []

    /// Returns false if the id is already being processed.
    func claim(_ id: UUID) -> Bool { inFlight.insert(id).inserted }
    func release(_ id: UUID) { inFlight.remove(id) }

    var keyIsSaved: Bool { maskedKey != nil }

    /// What is still needed before the mic works, one thing at a time. Nil when all is done.
    var nextStep: HomeView.Step? {
        if !keyboardEnabled { return .keyboard }
        if !micGranted { return .microphone }
        if !keyWorks { return .key }
        return fullAccess ? nil : .say
    }

    func reloadHistory() {
        let new = HistoryStore.shared()?.all() ?? []
        if new != records { records = new }
    }

    func delete(_ record: DictationRecord) {
        try? HistoryStore.shared()?.delete(id: record.id)
        reloadHistory()
    }

    func clearHistory() {
        try? HistoryStore.shared()?.clear()
        reloadHistory()
    }

    func didBecomeActive() {
        refresh()
        reloadHistory()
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

    // MARK: - The key

    /// What came out of saving, checking or deleting it.
    private(set) var keyMessage: String?
    private(set) var keyIsWrong = false
    private(set) var isCheckingKey = false
    /// OpenAI doesn't take the saved key, so nothing can be dictated with it.
    private(set) var keyIsRefused = false
    /// As far as anyone knows: without a connection it can't be checked.
    var keyWorks: Bool { keyIsSaved && !isCheckingKey && !keyIsRefused }

    func refreshKey() {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["TRY_OUT_KEY"] != nil { return maskedKey = APIKeyFormat.masked("sk-made-up-for-pictures") }
        #endif
        if let key = try? KeychainStore.shared().read() { maskedKey = APIKeyFormat.masked(key) } else { maskedKey = nil }
    }

    func saveKey(_ text: String) {
        guard let key = APIKeyFormat.normalized(text) else { return tellAboutKey(Strings.KeyEntry.wrongFormat, isWrong: true) }
        let store = KeychainStore.shared()
        do { try store.write(key) } catch { return tellAboutKey(Strings.KeyEntry.cannotSave, isWrong: true) }
        refreshKey()
        isCheckingKey = true
        Task {
            defer { isCheckingKey = false }
            do throws(DictationError) {
                try await OpenAIClient(secrets: store).validateKey()
                checked(nil)
            } catch { checked(error) }
        }
    }

    /// What came out of asking OpenAI about the saved key. Nil: it works.
    func checked(_ error: DictationError?) {
        keyIsRefused = switch error {
        case .invalidAPIKey, .noCredit, .spendLimit, .notAllowed, .unsupportedPlace: true
        default: false
        }
        tellAboutKey(error.map(Self.problem) ?? Strings.KeyEntry.works, isWrong: error != nil)
    }

    /// Before another one is entered. What is wrong with the saved one stays true.
    func forgetKeyMessage() { if !keyIsRefused { tellAboutKey(nil, isWrong: false) } }

    func deleteKey() {
        do {
            try KeychainStore.shared().delete()
            keyIsRefused = false
            tellAboutKey(Strings.KeyEntry.deleted, isWrong: false)
        } catch { tellAboutKey(Strings.KeyEntry.cannotDelete, isWrong: true) }
        refreshKey()
    }

    func tellAboutKey(_ text: String?, isWrong: Bool) { (keyMessage, keyIsWrong) = (text, isWrong) }

    private static func problem(_ error: DictationError) -> String {
        switch error {
        case .invalidAPIKey: Strings.KeyEntry.rejected
        case .noCredit: Strings.KeyEntry.noCredit
        case .spendLimit: Strings.KeyEntry.spendLimit
        case .notAllowed: Strings.KeyEntry.notAllowed
        case .unsupportedPlace: Strings.KeyEntry.unsupportedPlace
        case .busy: Strings.KeyEntry.busy
        case .network: Strings.KeyEntry.offline
        case .timeout, .server, .emptyResponse, .missingAPIKey: Strings.KeyEntry.notChecked
        }
    }

    // MARK: - History

    /// Its result goes to History only.
    func retry(_ id: UUID) {
        guard let history = HistoryStore.shared(), claim(id) else { return }
        let pipeline = DictationPipeline(client: OpenAIClient(secrets: KeychainStore.shared()), history: history, settings: .current)
        Task {
            _ = await pipeline.process(id)
            release(id)
            reloadHistory()
        }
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
