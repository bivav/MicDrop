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
                .onOpenURL { url in Task { await model.take(url) } }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { model.didBecomeActive() }
                }
        }
    }
}

/// Three flat pages in the system's own tab bar. Nothing on them opens another page.
struct RootView: View {
    enum Page { case home, history, settings }
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.page) {
            Tab(Strings.Home.title, systemImage: "house.fill", value: Page.home) { HomeView() }
            Tab(Strings.History.title, systemImage: "clock.fill", value: Page.history) { HistoryView() }
            Tab(Strings.Settings.title, systemImage: "gearshape.fill", value: Page.settings) { SettingsView() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .alert(model.voiceNoteProblem ?? "", isPresented: Binding { model.voiceNoteProblem != nil } set: { if !$0 { model.voiceNoteProblem = nil } }) {}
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

    /// The app's own, for why OpenAI refused the key. The key itself is only in the Keychain.
    @ObservationIgnored private let defaults: UserDefaults
    /// Asks OpenAI whether the saved key works.
    @ObservationIgnored private let tryKey: @MainActor () async throws(DictationError) -> Void

    @ObservationIgnored private let history: @MainActor () -> HistoryStore?
    @ObservationIgnored private let client: @MainActor () -> OpenAIClient

    static func openAI() -> OpenAIClient {
        #if DEBUG && targetEnvironment(simulator)
        if TryOut.isOn { return TryOut.client }
        #endif
        return OpenAIClient(secrets: KeychainStore.shared())
    }

    init(defaults: UserDefaults = .standard, tryKey: @escaping @MainActor () async throws(DictationError) -> Void = { () async throws(DictationError) in
             try await OpenAIClient(secrets: KeychainStore.shared()).validateKey()
         }, history: @escaping @MainActor () -> HistoryStore? = { .shared() },
         client: @escaping @MainActor () -> OpenAIClient = AppModel.openAI) {
        self.defaults = defaults
        self.tryKey = tryKey
        self.history = history
        self.client = client
        guard let refusal = defaults.string(forKey: Self.refusalKey).flatMap({ Self.refusals[$0] }) else { return }
        keyIsRefused = true
        tellAboutKey(Self.problem(refusal), isWrong: true)
    }

    var page = RootView.Page.home
    /// The one that was shared last. History opens it.
    private(set) var voiceNote: UUID?
    /// Why the last one couldn't be opened, until it was read.
    var voiceNoteProblem: String?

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
        let new = history()?.all() ?? []
        if new != records { records = new }
    }

    func delete(_ record: DictationRecord) {
        try? history()?.delete(id: record.id)
        reloadHistory()
    }

    func clearHistory() {
        try? history()?.clear()
        reloadHistory()
    }

    func didBecomeActive() {
        refresh()
        reloadHistory()
        writeStatus()
        recoverHistory()
        Task { await checkAgain() }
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
    /// OpenAI doesn't take the saved key, so nothing can be dictated with it. Remembered with why, or setup would look done after a restart.
    private(set) var keyIsRefused = false
    private static let refusalKey = "keyRefusal"
    private static let refusals: [String: DictationError] = ["invalid": .invalidAPIKey, "noCredit": .noCredit, "spendLimit": .spendLimit,
                                                             "notAllowed": .notAllowed, "unsupportedPlace": .unsupportedPlace]
    /// Changes when another key is saved or it is deleted: an answer about the one before says nothing any more.
    @ObservationIgnored private var keyChange = 0
    /// As far as anyone knows: without a connection it can't be checked.
    var keyWorks: Bool { keyIsSaved && !isCheckingKey && !keyIsRefused }

    func refreshKey() {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["TRY_OUT_KEY"] != nil { return maskedKey = APIKeyFormat.masked("sk-made-up-for-pictures") }
        #endif
        do { maskedKey = try KeychainStore.shared().read().map(APIKeyFormat.masked) } catch { return maskedKey = nil }
        // A new iPhone gets the refusal from the backup of the old one, but not the key.
        if maskedKey == nil, keyIsRefused {
            remember(refusal: nil)
            tellAboutKey(nil, isWrong: false)
        }
    }

    func saveKey(_ text: String) {
        guard let key = APIKeyFormat.normalized(text) else { return tellAboutKey(Strings.KeyEntry.wrongFormat, isWrong: true) }
        let store = KeychainStore.shared()
        do { try store.write(key) } catch { return tellAboutKey(Strings.KeyEntry.cannotSave, isWrong: true) }
        refreshKey()
        isCheckingKey = true
        keyChange += 1
        let change = keyChange
        Task {
            let problem = await whatIsWrong()
            guard change == keyChange else { return }
            isCheckingKey = false
            checked(problem)
        }
    }

    /// A refused key may work by now: credit was added, say. Without an answer it stays refused.
    func checkAgain() async {
        guard keyIsRefused, keyIsSaved, !isCheckingKey else { return }
        let change = keyChange, problem = await whatIsWrong()
        guard change == keyChange, problem.map(Self.isRefusal) ?? true else { return }
        checked(problem)
    }

    private func whatIsWrong() async -> DictationError? {
        do throws(DictationError) {
            try await tryKey()
            return nil
        } catch { return error }
    }

    private static func isRefusal(_ error: DictationError) -> Bool { refusals.values.contains(error) }

    /// What came out of asking OpenAI about the saved key. Nil: it works.
    func checked(_ error: DictationError?) {
        remember(refusal: error.flatMap { error in Self.refusals.first { $0.value == error }?.key })
        tellAboutKey(error.map(Self.problem) ?? Strings.KeyEntry.works, isWrong: error != nil)
    }

    private func remember(refusal: String?) {
        keyIsRefused = refusal != nil
        defaults.set(refusal, forKey: Self.refusalKey)
    }

    /// Before another one is entered. What is wrong with the saved one stays true.
    func forgetKeyMessage() { if !keyIsRefused { tellAboutKey(nil, isWrong: false) } }

    func deleteKey() {
        do {
            try KeychainStore.shared().delete()
            keyChange += 1
            isCheckingKey = false
            remember(refusal: nil)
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
    func retry(_ id: UUID) { Task { await write(id) } }

    private func write(_ id: UUID) async {
        guard let history = history(), claim(id) else { return }
        let pipeline = DictationPipeline(client: client(), history: history, settings: .current)
        // Going back to the other app meanwhile doesn't stop it. iOS closes an app that doesn't give this time back.
        var time = UIBackgroundTaskIdentifier.invalid
        func giveBack() {
            UIApplication.shared.endBackgroundTask(time)
            time = .invalid
        }
        time = UIApplication.shared.beginBackgroundTask { giveBack() }
        _ = await pipeline.process(id)
        release(id)
        reloadHistory()
        giveBack()
    }

    /// A sound file that was shared to MicDrop: see `shared/features/voice-notes.md`.
    func take(_ url: URL) async {
        // iOS copied it into the app's own folder.
        defer { if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) } }
        voiceNoteProblem = nil
        let record: DictationRecord
        do {
            guard let history = history() else { return voiceNoteProblem = Strings.Message.storageUnavailable }
            let note = try await VoiceNote(url)
            defer { note.deleteConverted() }
            record = try history.addVoiceNote(note.file, mimeType: note.mimeType, seconds: note.seconds)
        } catch VoiceNote.Problem.unreadable {
            return voiceNoteProblem = Strings.History.cannotOpen
        } catch VoiceNote.Problem.tooBig {
            return voiceNoteProblem = Strings.History.tooBig
        } catch {
            return voiceNoteProblem = Strings.Message.storageUnavailable
        }
        reloadHistory()
        (voiceNote, page) = (record.id, .history)
        await write(record.id)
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
        guard !recovering, let history = history() else { return }
        recovering = true
        try? history.prune(now: Date())
        if !AppSettings.current.keepsHistory { try? history.deleteReadVoiceNotes(now: Date()) }
        let pending = history.recoverable(now: Date())
        guard !pending.isEmpty else { recovering = false; historyRevision += 1; return }
        let settings = UserDefaults.appGroup.map(AppSettings.load(from:)) ?? AppSettings()
        let pipeline = DictationPipeline(client: client(), history: history, settings: settings)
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
