import UIKit
import DictationCore

/// What the model needs from the input view controller that hosts it.
@MainActor
protocol KeyboardHost: AnyObject {
    var textDocumentProxy: any UITextDocumentProxy { get }
    var hasFullAccess: Bool { get }
    /// True while the keyboard's view is in a window (the text session it was opened for is still live).
    var isKeyboardInWindow: Bool { get }
    /// Wires a button to the system's input-mode switcher (`handleInputModeList(from:with:)`).
    func attachInputModeSwitch(to button: UIButton)
}

/// Keyboard state: typing (shift, page, autocap, double-space) and the dictation mic flow.
@MainActor @Observable
final class KeyboardModel {
    enum MicState: Equatable {
        case idle
        case needsSetup(String)
        case recording(seconds: Int, level: Float, raw: Bool)
        case processing
        case error(String)
    }

    var mic: MicState = .idle
    /// Cleanup level shown on the idle strip's pill; mirrors the App Group setting.
    var cleanupLevel: CleanupLevel = .default
    /// A custom prompt overrides the level, so the pill shows "Custom" and doesn't cycle.
    var hasCustomPrompt = false

    // Key state is not observed by SwiftUI: the UIKit key grid redraws from `onKeyStateChange`, which fires
    // only when one of these values actually changes (never for a keystroke that leaves them as they were).
    @ObservationIgnored private(set) var shift: ShiftState = .off
    /// 0 letters, 1 symbols, 2 more symbols.
    @ObservationIgnored private(set) var page = 0
    @ObservationIgnored private(set) var showsGlobe = true
    @ObservationIgnored private(set) var returnLabel = "return"
    /// The return key is a primary action (send, go, search, done, join, next, route): drawn in the accent.
    @ObservationIgnored private(set) var returnIsPrimary = false
    /// Set when the host field asks for a specific keyboard appearance; nil follows the system color scheme.
    @ObservationIgnored private(set) var appearanceIsDark: Bool?
    /// Called synchronously after any key-state value above changes.
    @ObservationIgnored var onKeyStateChange: (@MainActor () -> Void)?
    /// Recent mic levels (0...1), oldest first, for the level bars.
    private(set) var levels: [Float] = Array(repeating: 0, count: KeyboardModel.levelCount)

    @ObservationIgnored weak var host: (any KeyboardHost)?

    // MARK: - Private state

    private static let levelCount = 12
    private static let doubleTapShiftWindow: TimeInterval = 0.3
    private static let doubleSpaceWindow: TimeInterval = 0.5
    /// Record IDs being recorded or processed in this process, so recovery never runs a record twice.
    private static var claimed: Set<UUID> = []

    @ObservationIgnored private let recorder: WebAudioRecorder
    @ObservationIgnored private let history: HistoryStore?
    /// One generator, kept prepared so each key's haptic fires without warm-up latency.
    @ObservationIgnored private lazy var haptic = UIImpactFeedbackGenerator(style: .light)

    @ObservationIgnored private var recordingID: UUID?
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var recordingStartedAt = Date()
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var chipTask: Task<Void, Never>?
    @ObservationIgnored private var backspaceTask: Task<Void, Never>?
    @ObservationIgnored private var lastShiftTap: Date?
    @ObservationIgnored private var lastSpaceTap: Date?
    /// Bumped on every appearance; work started in one appearance only touches the text field in that same one.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var isVisible = false

    init(recorder: WebAudioRecorder, history: HistoryStore?) {
        self.recorder = recorder
        self.history = history
    }

    private var proxy: (any UITextDocumentProxy)? { host?.textDocumentProxy }

    // MARK: - Lifecycle (called by the view controller)

    func willAppear() {
        session += 1
        isVisible = true
        if let host, let dir = Self.appGroupDirectory {
            try? SetupStatus(fullAccess: host.hasFullAccess).merged(into: dir)
        }
        let loaded = AppSettings.load(from: UserDefaults.appGroup ?? .standard)
        cleanupLevel = loaded.cleanupLevel
        hasCustomPrompt = loaded.hasCustomPrompt
        evaluateSetup()
        textDidChange()
        recoverPending()
    }

    func didAppear() {
        Task { await recorder.prepare() }
        guard host?.hasFullAccess == true else { return }
        haptic.prepare()
        // Warm up DNS/TLS to OpenAI so the first upload starts faster; the response is ignored.
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 5
        Task { _ = try? await URLSession.shared.data(for: request) }
    }

    func willDisappear() {
        isVisible = false
        backspaceTask?.cancel()
        backspaceTask = nil
        if case .recording = mic { stopAndProcess() }
    }

    /// The host field or its traits changed: refresh the return label, appearance and autocap.
    func textDidChange() {
        guard let proxy else { return }
        let returnType = proxy.returnKeyType ?? .default
        set(\.returnLabel, Self.returnLabel(for: returnType))
        set(\.returnIsPrimary, Self.isPrimaryReturn(returnType))
        switch proxy.keyboardAppearance ?? .default {
        case .dark: set(\.appearanceIsDark, true)
        case .light: set(\.appearanceIsDark, false)
        default: set(\.appearanceIsDark, nil)
        }
        updateAutoCapitalization()
    }

    /// The view controller reports whether the system needs a globe key.
    func setShowsGlobe(_ shows: Bool) { set(\.showsGlobe, shows) }

    /// Assigns a key-state value only when it differs, then tells the key grid once.
    private func set<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<KeyboardModel, Value>, _ value: Value) {
        guard self[keyPath: keyPath] != value else { return }
        self[keyPath: keyPath] = value
        onKeyStateChange?()
    }

    /// Cycle Light → Balanced → Polished and persist it; the next dictation reads it when processing starts.
    func cycleCleanupLevel() {
        guard !hasCustomPrompt else { return }
        let defaults = UserDefaults.appGroup ?? .standard
        var settings = AppSettings.load(from: defaults)
        settings.cleanupLevel = settings.cleanupLevel.next
        settings.save(to: defaults)
        cleanupLevel = settings.cleanupLevel
        keyFeedback()
    }

    // MARK: - Typing

    /// Light haptic on press, plus the system key click for keys; only with Full Access
    /// (haptics are unavailable without it). The click also honours the user's Keyboard Clicks setting.
    func keyFeedback(click: Bool = false) {
        guard host?.hasFullAccess == true else { return }
        haptic.impactOccurred()
        haptic.prepare()
        if click { UIDevice.current.playInputClick() }
    }

    func type(_ s: String) {
        guard let proxy else { return }
        let text = (page == 0 && shift != .off) ? s.uppercased() : s
        proxy.insertText(text)
        lastSpaceTap = nil
        // No need to re-read the document: the text now ends in a non-space character, which never
        // starts a sentence, so autocap would turn a one-shot shift off and leave a lock alone — exactly this.
        set(\.shift, TypingRules.shiftAfterCharacter(shift))
    }

    func space() {
        guard let proxy else { return }
        let now = Date()
        if let last = lastSpaceTap, now.timeIntervalSince(last) < Self.doubleSpaceWindow,
           TypingRules.doubleSpaceReplacement(before: proxy.documentContextBeforeInput) {
            proxy.deleteBackward()
            proxy.insertText(". ")
            lastSpaceTap = nil
        } else {
            proxy.insertText(" ")
            lastSpaceTap = now
        }
        set(\.page, 0)
        updateAutoCapitalization()
    }

    func returnKey() {
        proxy?.insertText("\n")
        lastSpaceTap = nil
        updateAutoCapitalization()
    }

    func backspace() {
        proxy?.deleteBackward()
        lastSpaceTap = nil
        updateAutoCapitalization()
    }

    func deleteWord() {
        guard let proxy else { return }
        let count = max(1, Self.wordDeletionCount(before: proxy.documentContextBeforeInput))
        for _ in 0..<count { proxy.deleteBackward() }
        lastSpaceTap = nil
        updateAutoCapitalization()
    }

    /// Backspace pressed: delete once, repeat after 0.4 s every 0.08 s, and delete whole words after 1.5 s.
    func backspacePressBegan() {
        backspaceTask?.cancel()
        backspace()
        backspaceTask = Task { [weak self] in
            let start = ContinuousClock.now
            do {
                try await Task.sleep(for: .seconds(0.4))
                while !Task.isCancelled {
                    // Nothing left before the cursor: stop rather than keep firing deletes.
                    guard let self, self.proxy?.documentContextBeforeInput != "" else { return }
                    if ContinuousClock.now - start >= .seconds(1.5) { self.deleteWord() } else { self.backspace() }
                    try await Task.sleep(for: .seconds(0.08))
                }
            } catch {}
        }
    }

    func backspacePressEnded() {
        backspaceTask?.cancel()
        backspaceTask = nil
    }

    func tapShift() {
        let now = Date()
        let doubleTap = lastShiftTap.map { now.timeIntervalSince($0) < Self.doubleTapShiftWindow } ?? false
        set(\.shift, TypingRules.nextShift(after: shift, doubleTap: doubleTap))
        lastShiftTap = doubleTap ? nil : now
    }

    func showPage(_ newPage: Int) {
        set(\.page, newPage)
        if newPage == 0 { updateAutoCapitalization() }
    }

    func attachGlobe(_ button: UIButton) {
        host?.attachInputModeSwitch(to: button)
    }

    private func updateAutoCapitalization() {
        guard let proxy, shift != .locked else { return }
        if proxy.autocapitalizationType == UITextAutocapitalizationType.none {
            set(\.shift, .off)
            return
        }
        set(\.shift, TypingRules.shouldAutoCapitalize(before: proxy.documentContextBeforeInput) ? .once : .off)
    }

    /// Characters to delete for "delete word": trailing whitespace, then the run of non-whitespace before it.
    static func wordDeletionCount(before: String?) -> Int {
        guard let before else { return 0 }
        var chars = Array(before)
        var count = 0
        while let last = chars.last, last.isWhitespace { chars.removeLast(); count += 1 }
        while let last = chars.last, !last.isWhitespace { chars.removeLast(); count += 1 }
        return count
    }

    private static func returnLabel(for type: UIReturnKeyType) -> String {
        switch type {
        case .go: "go"
        case .google, .yahoo, .search: "search"
        case .join: "join"
        case .next: "next"
        case .route: "route"
        case .send: "send"
        case .done: "done"
        case .emergencyCall: "SOS"
        case .continue: "continue"
        default: "return"
        }
    }

    private static func isPrimaryReturn(_ type: UIReturnKeyType) -> Bool {
        switch type {
        case .send, .go, .google, .yahoo, .search, .done, .join, .next, .route: true
        default: false
        }
    }

    // MARK: - Setup gate

    private static var appGroupDirectory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID)
    }

    /// Disables the mic with a message when something needed for dictation is missing.
    private func evaluateSetup() {
        guard let host else { return }
        let message: String?
        if !host.hasFullAccess {
            message = "Turn on Full Access in Settings"
        } else if (try? KeychainStore.shared().read()) == nil {
            message = "Add your OpenAI key in the app"
        } else if let dir = Self.appGroupDirectory, SetupStatus.read(from: dir).micGranted == false {
            message = "Allow microphone in the app"
        } else if history == nil {
            message = "Storage unavailable"
        } else {
            message = nil
        }
        switch mic {
        case .recording, .processing:
            break // never interrupt a dictation in progress
        default:
            if let message {
                chipTask?.cancel()
                mic = .needsSetup(message)
            } else if case .needsSetup = mic {
                mic = .idle
            }
        }
    }

    // MARK: - Mic

    func tapMic() {
        switch mic {
        case .idle, .error: startRecording(raw: false)
        case .recording: stopAndProcess()
        case .needsSetup, .processing: break
        }
    }

    /// Long press starts a raw (no cleanup) recording; while recording it stops like a tap.
    func longPressMic() {
        switch mic {
        case .idle, .error: startRecording(raw: true)
        case .recording: stopAndProcess()
        case .needsSetup, .processing: break
        }
    }

    private func startRecording(raw: Bool) {
        guard !isStarting, recordingID == nil, let history else { return }
        chipTask?.cancel()
        let record: DictationRecord
        do {
            record = try history.begin(mimeType: "audio/mp4", rawMode: raw)
        } catch {
            showChip("Storage unavailable", for: 3)
            return
        }
        let id = record.id
        Self.claimed.insert(id)
        isStarting = true
        let startSession = session
        recorder.onChunk = { data in try? history.appendAudio(data, to: id) }
        recorder.onLevel = { [weak self] level in self?.levelChanged(level) }

        Task {
            defer { isStarting = false }
            await recorder.prepare()
            do {
                try await recorder.start()
            } catch {
                recorder.onChunk = nil
                recorder.onLevel = nil
                discard(record)
                showChip("Mic unavailable — check Full Access & mic permission", for: 3)
                return
            }
            if let mime = recorder.mimeType, mime != record.mimeType {
                var updated = record
                updated.mimeType = mime
                try? history.update(updated)
            }
            recordingID = id
            recordingStartedAt = Date()
            levels = Array(repeating: 0, count: Self.levelCount)
            mic = .recording(seconds: 0, level: 0, raw: raw)
            startTimer()
            // The keyboard went away while the recorder was starting: stop right away.
            if !isActive(startSession) { stopAndProcess() }
        }
    }

    private func startTimer() {
        let maxSeconds = AppSettings.load(from: UserDefaults.appGroup ?? .standard).maxRecordingSeconds
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            var seconds = 0
            while true {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, case .recording(_, let level, let raw) = self.mic else { return }
                seconds += 1
                self.mic = .recording(seconds: seconds, level: level, raw: raw)
                if seconds >= maxSeconds {
                    self.stopAndProcess()
                    return
                }
            }
        }
    }

    private func levelChanged(_ level: Float) {
        guard case .recording(let seconds, _, let raw) = mic else { return }
        mic = .recording(seconds: seconds, level: level, raw: raw)
        levels.removeFirst()
        levels.append(level)
    }

    private func stopAndProcess() {
        guard let id = recordingID, let history else { return }
        recordingID = nil
        timerTask?.cancel()
        timerTask = nil
        let stopSession = session
        let elapsed = Date().timeIntervalSince(recordingStartedAt)
        mic = .processing

        Task {
            let duration = (try? await recorder.stop()) ?? elapsed
            recorder.onChunk = nil
            recorder.onLevel = nil
            if var record = history.all().first(where: { $0.id == id }) {
                record.duration = duration
                record.status = .pending
                try? history.update(record)
            }
            let outcome = await makePipeline(history).process(id)
            Self.claimed.remove(id)

            guard isActive(stopSession) else {
                // Hidden or reopened elsewhere: never type into another field; the result is in History.
                mic = .idle
                return
            }
            switch outcome {
            case .insert(let text):
                if let proxy {
                    proxy.insertText(TypingRules.textToInsert(dictated: text, before: proxy.documentContextBeforeInput))
                }
                mic = .idle
                updateAutoCapitalization()
            case .nothing:
                showChip("Didn't catch that", for: 2)
            case .failed(let error):
                showChip(error.chipText, for: 3)
            }
        }
    }

    /// Processes records left pending (or orphaned mid-recording) into History, without inserting anything.
    private func recoverPending() {
        guard let history else { return }
        if case .needsSetup = mic { return }
        let ids = history.recoverable(now: Date()).map(\.id).filter { !Self.claimed.contains($0) }
        guard !ids.isEmpty else { return }
        Self.claimed.formUnion(ids)
        let pipeline = makePipeline(history)
        Task {
            for id in ids {
                _ = await pipeline.process(id)
                Self.claimed.remove(id)
            }
        }
    }

    /// The recorder never started: drop the record's audio and mark it empty (HistoryStore has no record removal).
    private func discard(_ record: DictationRecord) {
        guard let history else { return }
        var updated = record
        updated.status = .empty
        try? history.update(updated)
        try? history.deleteAudio(for: record.id)
        Self.claimed.remove(record.id)
    }

    private func makePipeline(_ history: HistoryStore) -> DictationPipeline {
        DictationPipeline(client: OpenAIClient(secrets: KeychainStore.shared()),
                          history: history,
                          settings: AppSettings.load(from: UserDefaults.appGroup ?? .standard))
    }

    private func isActive(_ startedIn: Int) -> Bool {
        isVisible && session == startedIn && host?.isKeyboardInWindow == true
    }

    private func showChip(_ text: String, for seconds: Double) {
        chipTask?.cancel()
        mic = .error(text)
        chipTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, self.mic == .error(text) else { return }
            self.mic = .idle
        }
    }
}
