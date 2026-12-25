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

    /// A style the last dictation can be shown in: the raw transcript, or a cleanup level.
    enum DictationStyle: Hashable {
        case raw
        case level(CleanupLevel)

        var level: CleanupLevel? {
            if case .level(let level) = self { level } else { nil }
        }
    }

    /// The last inserted dictation, kept so it can be re-styled in place.
    struct RestyleState: Equatable {
        let raw: String
        /// Exactly what is in the text field (after `TypingRules.textToInsert`).
        var inserted: String
        /// The style that produced `inserted`; nil when a custom prompt did.
        var selected: DictationStyle?
        /// The style being fetched, if any.
        var pending: DictationStyle?
        /// Text each style already produced (before insertion spacing), so switching back is instant and identical.
        var results: [DictationStyle: String] = [:]
        /// The field `inserted` went into; re-styling only edits that same field.
        let documentID: UUID?
    }

    /// "Fix typos": fetching a fix, or offering Undo after one until the text changes.
    enum ProofreadState: Equatable {
        case fixing
        case undo(original: String, fixed: String, at: FieldPlace)
    }

    /// What stands in for the keys, if anything. In emoji search and while a copied text is edited the letters are there,
    /// but type into `emojiQuery` and `draft` instead of the app. While editing, the emoji panel can stand in for them.
    enum Mode { case letters, emoji, emojiSearch, clipboard, clipEdit }

    /// Where the cursor is, as far as the keyboard can tell: the field and the text shown around the cursor.
    struct FieldPlace: Equatable {
        let documentID: UUID?
        let before: String
        let after: String
    }

    var mic: MicState = .idle
    /// The voice screen replaces the keys: entered when a dictation starts, left with ✕ (or ⌨ when idle).
    private(set) var voiceMode = false {
        didSet {
            if voiceMode { mode = .letters }
            if oldValue != voiceMode { onVoiceModeChange?(voiceMode) }
        }
    }
    private(set) var mode = Mode.letters {
        didSet {
            guard oldValue != mode else { return }
            var typesElsewhere = oldValue == .emojiSearch || mode == .emojiSearch
            if draft != nil, mode != .clipEdit, mode != .emoji {
                draft = nil // saved, or left as it was
                typesElsewhere = true
            }
            if typesElsewhere { typingTargetChanged() }
            clips.isOpen = mode == .clipboard
            onModeChange?(mode)
        }
    }
    @ObservationIgnored var onModeChange: (@MainActor (Mode) -> Void)?
    /// What is typed in emoji search. Never reaches the app, the suggestions or the learned words.
    @ObservationIgnored private(set) var emojiQuery = "" {
        didSet { if oldValue != emojiQuery { onEmojiQueryChange?() } }
    }
    @ObservationIgnored var onEmojiQueryChange: (@MainActor () -> Void)?
    /// The copied text that is being edited, if any. What is typed there reaches nothing else either.
    @ObservationIgnored private(set) var draft: ClipDraft? {
        didSet { if oldValue != draft { onDraftChange?() } }
    }
    @ObservationIgnored var onDraftChange: (@MainActor () -> Void)?
    @ObservationIgnored let clips: Clips
    /// There is no clipboard button in password boxes.
    private(set) var hasClipboard = true
    @ObservationIgnored private(set) lazy var emojiHistory = EmojiHistory.load(from: UserDefaults.appGroup ?? .standard)
    @ObservationIgnored var onVoiceModeChange: (@MainActor (Bool) -> Void)?
    /// True when enough hand-typed text exists to offer "Fix typos" on the idle strip.
    private(set) var canProofread = false
    private(set) var proofread: ProofreadState?
    /// Something was typed in this field and is still there: the strip shows suggestions instead of the pill.
    private var isTyping = false
    /// Best first. Not observed: the suggestion bar's labels update from `onSuggestionsChange`.
    @ObservationIgnored private(set) var suggestions: [String] = [] {
        didSet { if oldValue != suggestions { onSuggestionsChange?(suggestions) } }
    }
    @ObservationIgnored var onSuggestionsChange: (@MainActor ([String]) -> Void)?
    /// Non-nil while the re-style chip row is offered on the idle strip.
    private(set) var restyle: RestyleState?
    /// Cleanup level shown on the idle strip's pill; mirrors the App Group setting.
    var cleanupLevel: CleanupLevel = .default
    /// A custom prompt overrides the level, so the pill shows "Custom" and doesn't cycle.
    var hasCustomPrompt = false
    @ObservationIgnored private var swipeTyping = true

    // Key state is not observed by SwiftUI: the UIKit key grid redraws from `onKeyStateChange`, which fires
    // only when one of these values actually changes (never for a keystroke that leaves them as they were).
    @ObservationIgnored private(set) var shift: ShiftState = .off
    /// 0 letters, 1 symbols, 2 more symbols.
    @ObservationIgnored private(set) var page = 0
    @ObservationIgnored private(set) var showsGlobe = true
    @ObservationIgnored private(set) var returnLabel = Strings.Key.returnKey
    /// The return key is a primary action (send, go, search, done, join, next, route): drawn in the accent.
    @ObservationIgnored private(set) var returnIsPrimary = false
    /// Called synchronously after any key-state value above changes.
    @ObservationIgnored var onKeyStateChange: (@MainActor () -> Void)?
    /// Recent mic levels (0...1), oldest first, for the level bars.
    private(set) var levels: [Float] = Array(repeating: 0, count: KeyboardModel.levelCount)

    @ObservationIgnored weak var host: (any KeyboardHost)?

    // MARK: - Private state

    private static let levelCount = 12
    private static let doubleTapShiftWindow = Design.Time.doubleTapShift
    private static let doubleSpaceWindow = Design.Time.doubleSpace
    /// Resting longer than this on a letter changes nothing more.
    private static let longestRest = Design.Time.longestRest
    /// How long a new recording waits for the previous recorder stop before starting anyway.
    private static let pendingStopTimeout: Duration = .seconds(3)
    /// How long to wait for the end of a recording before going on with what has arrived.
    private static let stopTimeout: Duration = .seconds(5)
    /// Recordings shorter than this, or with less audio than `minAudioBytes`, are dropped without any API call.
    private static let minRecordingDuration = Design.Time.shortestRecording
    private static let minAudioBytes = 1024
    /// Record IDs being recorded or processed in this process, so recovery never runs a record twice.
    private static var claimed: Set<UUID> = []

    @ObservationIgnored private let recorder: WebAudioRecorder
    @ObservationIgnored private let history: HistoryStore?
    /// One generator, kept prepared so each key's haptic fires without warm-up latency.
    @ObservationIgnored private lazy var haptic = UIImpactFeedbackGenerator(style: .light)

    @ObservationIgnored private var recordingID: UUID?
    /// The field the user began dictating into; the result is only typed into that same field.
    @ObservationIgnored private var dictationDocument: UUID?
    /// The recorder stopped by itself.
    @ObservationIgnored private var recorderFailed = false
    /// The latest recorder stop; a new recording waits for it so it can't be stopped by a stale cancel.
    @ObservationIgnored private var pendingStop: Task<TimeInterval?, Never>?
    /// The record being transcribed/cleaned (set between stop and outcome).
    @ObservationIgnored private var currentRecordID: UUID?
    /// From the mic tap until the recorder runs. The voice screen shows it, so it never looks like listening before it is.
    private(set) var isStarting = false
    /// When the mic was tapped (or held) to start, so a double tap isn't taken for "done".
    @ObservationIgnored private var startedAt = ContinuousClock.now
    /// Changes when a start is cancelled, so the abandoned start cleans up after itself.
    @ObservationIgnored private var startToken = UUID()
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var recordingStartedAt = Date()
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var chipTask: Task<Void, Never>?
    /// The in-flight stop/transcribe/cleanup task, cancelled by `cancelDictation`.
    @ObservationIgnored private var processingTask: Task<Void, Never>?
    /// Identifies the current dictation; cancelling (or starting another) replaces it, so a late result is dropped.
    @ObservationIgnored private var dictationToken = UUID()
    @ObservationIgnored private var restyleTask: Task<Void, Never>?
    @ObservationIgnored private var restyleExpiry: Task<Void, Never>?
    @ObservationIgnored private var restyleToken = UUID()
    /// True while `applyRestyle` is editing the field, so its own deletes don't look like a user edit.
    @ObservationIgnored private var isReplacing = false
    /// What the user typed by hand since the last dictation/field change (see `TypedRun`).
    @ObservationIgnored private var typedRun = TypedRun()
    /// The field `typedRun` was typed into.
    @ObservationIgnored private var typedRunDocument: UUID?
    @ObservationIgnored private var proofreadTask: Task<Void, Never>?
    @ObservationIgnored private var proofreadToken = UUID()
    /// "Fix typos" is stepping the cursor through the message (a moment): a key now would land in the wrong place.
    @ObservationIgnored private var isReadingMessage = false
    /// Until then, a slow app may still be catching up with a fix.
    @ObservationIgnored private var undoSettlesBy = Date.distantPast
    @ObservationIgnored private var suggestionTask: Task<Void, Never>?
    /// What `suggestions` are for.
    @ObservationIgnored private var suggestedContext: TypingContext?
    /// The field holds ordinary writing, not a password, code, email...: words are suggested and learned.
    @ObservationIgnored private var fieldTakesWords = true
    /// The field holds a message, whatever its autocorrection setting: "Fix typos" works in it.
    @ObservationIgnored private var fieldHoldsWriting = true
    /// The space before the cursor came with a picked suggestion.
    @ObservationIgnored private var endsWithAutoSpace = false
    /// The swipe under way.
    @ObservationIgnored private var swipe: Swipe?
    /// The word just swiped, while it can still be swapped or taken back.
    @ObservationIgnored private var swiped: SwipedWord?
    /// The dictation just inserted, in its latest style, until its words are learned.
    @ObservationIgnored private var dictated: String?
    @ObservationIgnored private var swipeHabits = WordSuggester.SwipeHabits()
    @ObservationIgnored private var backspaceTask: Task<Void, Never>?
    @ObservationIgnored private var lastShiftTap: Date?
    /// The shift key is physically down: letters stay uppercase and autocap doesn't touch shift.
    @ObservationIgnored private var shiftHeld = false
    @ObservationIgnored private var typedDuringShiftHold = false
    @ObservationIgnored private var lastSpaceTap: Date?
    /// Bumped on every appearance; work started in one appearance only touches the text field in that same one.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var isVisible = false

    init(recorder: WebAudioRecorder, history: HistoryStore?, clips: Clips = Clips()) {
        self.recorder = recorder
        self.history = history
        self.clips = clips
    }

    private var proxy: (any UITextDocumentProxy)? { host?.textDocumentProxy }

    /// The character just before the cursor (what key targeting judges the next tap by).
    var characterBeforeCursor: Character? {
        if mode == .emojiSearch { return emojiQuery.last }
        if let draft { return draft.before.last }
        return proxy?.documentContextBeforeInput?.last
    }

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
        swipeTyping = loaded.swipeTyping
        evaluateSetup()
        textDidChange()
        clips.opened(hasFullAccess: host?.hasFullAccess == true)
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
        Task { _ = try? await URLSession.openAI.data(for: request) }
    }

    func willDisappear() {
        isVisible = false
        voiceMode = false // always reopen on the keys
        mode = .letters
        clips.closed()
        clearRestyle()
        cancelProofread()
        resetTypedRun()
        backspaceTask?.cancel()
        backspaceTask = nil
        shiftHeld = false
        typedDuringShiftHold = false
        if isStarting { cancelStart() }
        if case .recording = mic { stopAndProcess() }
    }

    /// The host field or its traits changed: refresh the return label and autocap.
    func textDidChange() {
        guard let proxy else { return }
        let returnType = proxy.returnKeyType ?? .default
        set(\.returnLabel, Self.returnLabel(for: returnType))
        set(\.returnIsPrimary, Self.isPrimaryReturn(returnType))
        if restyle != nil, !isReplacing, !restyleTargetMatches() || restyleDeleteCount() == nil { clearRestyle() }
        if !isReplacing, !typedRun.text.isEmpty, !typedRunStillMatches() {
            // The cursor moved or the field changed under us: the mirror no longer describes what's there.
            resetTypedRun(stillTyping: proxy.fieldID == typedRunDocument)
        }
        // After the reset, which learns from what was typed in the field as it was.
        fieldHoldsWriting = Self.holdsWriting(proxy)
        fieldTakesWords = fieldHoldsWriting && proxy.autocorrectionType != .no
        let isPassword = Self.isPassword(proxy)
        if hasClipboard == isPassword { hasClipboard = !isPassword }
        if isPassword, mode == .clipboard || draft != nil { showLetters(leavingDraft: true) }
        if !isReplacing, case .undo(let original, let fixed, let place) = proofread, place != fieldPlace {
            let now = fieldPlace
            if Date() < undoSettlesBy, now.documentID == place.documentID, !now.before.isEmpty,
               place.before.hasSuffix(now.before) || now.before.hasSuffix(place.before) {
                proofread = .undo(original: original, fixed: fixed, at: now) // the app caught up with the fix
            } else {
                cancelProofread() // sent, or the cursor moved
            }
        }
        updateCanProofread()
        if !isReplacing { updateSuggestions() }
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
        if page == 0 { set(\.shift, TypingRules.shiftBeforeCharacter(shift, shiftHeld: shiftHeld)) }
        let text = (page == 0 && shift != .off) ? s.uppercased() : s
        if mode == .emojiSearch {
            emojiQuery += text
            shiftAfterCharacter()
        } else {
            insert(text)
        }
    }

    /// Types into the app, also while searching emoji, or into the copied text that is being edited.
    private func insert(_ text: String) {
        if draft != nil {
            draft?.insert(text)
            lastSpaceTap = nil
            return shiftAfterCharacter()
        }
        guard let proxy, !isReadingMessage else { return }
        clearRestyle()
        if endsWithAutoSpace, ".,?!;:)".contains(text), proxy.documentContextBeforeInput?.last == " " {
            // Punctuation goes right after the picked word.
            proxy.deleteBackward()
            proxy.insertText(text)
            noteTyped(text, deleting: 1)
        } else {
            proxy.insertText(text)
            noteTyped(text)
        }
        lastSpaceTap = nil
        shiftAfterCharacter()
    }

    /// No need to re-read the document: the text now ends in a non-space character, which never
    /// starts a sentence, so autocap would turn a one-shot shift off and leave a lock alone — exactly this.
    private func shiftAfterCharacter() {
        if shiftHeld { typedDuringShiftHold = true }
        set(\.shift, TypingRules.shiftAfterCharacter(shift, shiftHeld: shiftHeld))
    }

    func space() {
        if mode == .emojiSearch {
            if let last = emojiQuery.last, last != " " { emojiQuery += " " }
            set(\.page, 0)
            return
        }
        let now = Date()
        if let before = draft?.before {
            let isSecond = lastSpaceTap.map { now.timeIntervalSince($0) < Self.doubleSpaceWindow } ?? false
                && TypingRules.doubleSpaceReplacement(before: before)
            if isSecond { draft?.deleteBackward() }
            draft?.insert(isSecond ? ". " : " ")
            lastSpaceTap = isSecond ? nil : now
            set(\.page, 0)
            return updateAutoCapitalization()
        }
        guard let proxy, !isReadingMessage else { return }
        clearRestyle()
        if endsWithAutoSpace, proxy.documentContextBeforeInput?.last == " " {
            // The picked word already brought its space: this tap is that space.
            endsWithAutoSpace = false
            lastSpaceTap = now
            if swiped != nil { // kept: on to the next word
                swiped = nil
                updateSuggestions()
            }
        } else if let last = lastSpaceTap, now.timeIntervalSince(last) < Self.doubleSpaceWindow,
           TypingRules.doubleSpaceReplacement(before: proxy.documentContextBeforeInput) {
            proxy.deleteBackward()
            proxy.insertText(". ")
            noteTyped(". ", deleting: 1)
            lastSpaceTap = nil
        } else {
            proxy.insertText(" ")
            noteTyped(" ")
            lastSpaceTap = now
        }
        set(\.page, 0)
        updateAutoCapitalization()
    }

    func returnKey() {
        if mode == .emojiSearch { return closeEmojiSearch() }
        if draft != nil { return changeDraft { $0.insert("\n") } }
        guard !isReadingMessage else { return }
        clearRestyle()
        proxy?.insertText("\n")
        noteTyped("\n")
        lastSpaceTap = nil
        updateAutoCapitalization()
    }

    func backspace() {
        if mode == .emojiSearch {
            _ = emojiQuery.popLast()
            return
        }
        if draft != nil { return changeDraft { $0.deleteBackward() } }
        guard !isReadingMessage, !takeBackSwipe() else { return }
        clearRestyle()
        proxy?.deleteBackward()
        noteTyped("", deleting: 1)
        lastSpaceTap = nil
        updateAutoCapitalization()
    }

    func deleteWord() {
        if mode == .emojiSearch {
            emojiQuery.removeLast(TypingRules.wordDeletionCount(before: emojiQuery))
            return
        }
        if draft != nil { return changeDraft { $0.deleteWord() } }
        guard let proxy, !isReadingMessage else { return }
        clearRestyle()
        let count = max(1, TypingRules.wordDeletionCount(before: proxy.documentContextBeforeInput))
        for _ in 0..<count { proxy.deleteBackward() }
        noteTyped("", deleting: count)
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
                    guard let self, self.hasTextToDelete else { return }
                    if ContinuousClock.now - start >= .seconds(1.5) { self.deleteWord() } else { self.backspace() }
                    try await Task.sleep(for: .seconds(0.08))
                }
            } catch {}
        }
    }

    private var hasTextToDelete: Bool {
        if mode == .emojiSearch { return !emojiQuery.isEmpty }
        if let draft { return !draft.before.isEmpty }
        return proxy?.documentContextBeforeInput != ""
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

    /// Shift pressed and held (after `tapShift`): letters typed until release stay uppercase, like iOS.
    func shiftHoldBegan() {
        shiftHeld = true
        typedDuringShiftHold = false
    }

    /// Shift released: if it was used as a modifier, shift turns off (a lock stays); a plain tap is unchanged.
    /// `letterPressed`: a letter is still under a finger.
    func shiftHoldEnded(letterPressed: Bool = false) {
        guard shiftHeld else { return }
        shiftHeld = false
        set(\.shift, TypingRules.shiftAfterHoldRelease(shift, typedDuringHold: typedDuringShiftHold,
                                                       letterPressed: letterPressed))
        typedDuringShiftHold = false
    }

    func showPage(_ newPage: Int) {
        set(\.page, newPage)
        if newPage == 0 { updateAutoCapitalization() }
    }

    // MARK: - Emoji

    /// The emoji key; while searching it goes back to the panel.
    func showEmoji() { mode = .emoji }

    /// ABC on the emoji panel and the clipboard: back to the letters, which may be typing into a copied text.
    func showLetters() { showLetters(leavingDraft: false) }

    private func showLetters(leavingDraft: Bool) {
        mode = draft == nil || leavingDraft ? .letters : .clipEdit
        showPage(0)
    }

    /// 🔍 on the emoji panel. Its field would be where a copied text is edited, so not then.
    func searchEmoji() { if draft == nil { mode = .emojiSearch } }

    /// Back to the panel (✕, return).
    func closeEmojiSearch() { if mode == .emojiSearch { mode = .emoji } }

    /// Emoji search or editing a copied text began or ended: the keys now type somewhere else, so nothing carries over.
    private func typingTargetChanged() {
        backspacePressEnded() // held through the change, it would delete in the other place
        emojiQuery = ""
        lastSpaceTap = nil
        set(\.page, 0)
        if mode == .emojiSearch { set(\.shift, .off) } else { updateAutoCapitalization() }
    }

    /// Into the app, while searching too, or into the copied text that is being edited.
    func insertEmoji(_ emoji: String) {
        insert(emoji)
        emojiHistory.used(emoji)
        emojiHistory.save(to: UserDefaults.appGroup ?? .standard)
    }

    /// Picked from the skin tones: typed, and remembered for this emoji.
    func insertEmoji(_ base: String, tone: EmojiTone?) {
        emojiHistory.setTone(tone, for: base)
        insertEmoji(emojiHistory.preferred(base))
    }

    // MARK: - Clipboard

    /// The strip has room for its button: nothing else needs it.
    var offersClipboard: Bool {
        hasClipboard && mode != .clipboard && mic == .idle && !isStarting && restyle == nil && proofread == nil && !showsSuggestions
    }

    /// The clipboard button, in the strip and in the bar of the emoji panel.
    func openClipboard() { if hasClipboard, draft == nil { mode = .clipboard } }

    /// Types a copied text exactly as it is. It wasn't typed by hand, so its words aren't learned.
    func typeClip(_ id: UUID) {
        guard let proxy, !isReadingMessage, let text = clips.text(of: id) else { return }
        clearRestyle()
        if proofread != nil { cancelProofread() }
        resetTypedRun()
        proxy.insertText(text)
        lastSpaceTap = nil
        updateCanProofread()
        showLetters()
    }

    func editClip(_ id: UUID) {
        guard mode == .clipboard, let text = clips.text(of: id) else { return }
        draft = ClipDraft(id: id, text: text)
        mode = .clipEdit
        typingTargetChanged()
    }

    /// ✓
    func saveDraft() {
        guard let draft, draft.canBeSaved else { return }
        clips.edit(draft.id, to: draft.text)
        closeDraft()
    }

    /// ✕
    func closeDraft() { if draft != nil { mode = .clipboard } }

    /// A tap in the text, so many UTF-16 units from its start.
    func moveDraftCursor(to offset: Int) { if draft != nil { changeDraft { $0.moveCursor(to: offset) } } }

    private func changeDraft(_ change: (inout ClipDraft) -> Void) {
        guard var changed = draft else { return }
        change(&changed)
        draft = changed
        lastSpaceTap = nil
        updateAutoCapitalization()
    }

    func attachGlobe(_ button: UIButton) {
        host?.attachInputModeSwitch(to: button)
    }

    private func updateAutoCapitalization() {
        guard let proxy, mode != .emojiSearch, shift != .locked, !shiftHeld else { return }
        if let draft {
            set(\.shift, TypingRules.shouldAutoCapitalize(before: draft.before) ? .once : .off)
            return
        }
        if proxy.autocapitalizationType == UITextAutocapitalizationType.none {
            set(\.shift, .off)
            return
        }
        set(\.shift, TypingRules.shouldAutoCapitalize(before: proxy.documentContextBeforeInput) ? .once : .off)
    }

    private static func returnLabel(for type: UIReturnKeyType) -> String {
        switch type {
        case .go: Strings.Key.go
        case .google, .yahoo, .search: Strings.Key.search
        case .join: Strings.Key.join
        case .next: Strings.Key.next
        case .route: Strings.Key.route
        case .send: Strings.Key.send
        case .done: Strings.Key.done
        case .emergencyCall: Strings.Key.sos
        case .continue: Strings.Key.continueKey
        default: Strings.Key.returnKey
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
            message = Strings.Message.fullAccessOff
        } else if (try? KeychainStore.shared().read()) == nil {
            message = Strings.Message.addKey
        } else if let dir = Self.appGroupDirectory, SetupStatus.read(from: dir).micGranted == false {
            message = Strings.Message.allowMicrophone
        } else if history == nil {
            message = Strings.Message.storageUnavailable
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

    /// ✕ (or ⌨ when idle) on the voice screen: drops a dictation in flight and brings the keys back.
    func closeVoice() {
        guard voiceMode else { return }
        if canCancel { cancelDictation() } else { keyFeedback() }
        voiceMode = false
    }

    func tapMic() {
        switch mic {
        case .idle, .error:
            voiceMode = true
            startRecording(raw: false)
        case .recording: finishRecording()
        case .needsSetup, .processing: break
        }
    }

    /// Long press starts a raw (no cleanup) recording; while recording it stops like a tap.
    func longPressMic() {
        switch mic {
        case .idle, .error:
            voiceMode = true
            startRecording(raw: true)
        case .recording: finishRecording()
        case .needsSetup, .processing: break
        }
    }

    /// The second tap of a double tap on the mic is not "done".
    private func finishRecording() {
        guard MicTap.finishes(at: .now, startedAt: startedAt) else { return }
        stopAndProcess()
    }

    /// Abandons a dictation whose recorder is still starting; the next start waits for it to be stopped.
    private func cancelStart() {
        startToken = UUID()
        isStarting = false
        detachRecorder()
        let starting = startTask
        startTask = nil
        pendingStop = Task {
            await starting?.value
            return try? await recorder.stop()
        }
    }

    private func startRecording(raw: Bool) {
        guard !isStarting, recordingID == nil, let history else { return }
        startedAt = .now
        chipTask?.cancel()
        if case .error = mic { mic = .idle } // an earlier message doesn't stay over the new dictation
        clearRestyle()
        cancelProofread()
        let record: DictationRecord
        do {
            record = try history.begin(mimeType: "audio/mp4", rawMode: raw)
        } catch {
            showChip(Strings.Message.storageUnavailable, for: 3)
            return
        }
        let id = record.id
        Self.claimed.insert(id)
        isStarting = true
        let token = UUID()
        startToken = token
        let startSession = session
        dictationDocument = proxy?.fieldID
        recorderFailed = false

        startTask = Task {
            defer { if token == startToken { isStarting = false } }
            if let stop = pendingStop {
                // A wedged stop must not block dictation forever: after the timeout start anyway. The recorder
                // drops any late level/chunk message from that stale recording (it carries an older generation).
                _ = await Self.wait(for: stop, timeout: Self.pendingStopTimeout)
            }
            guard token == startToken else { return discard(record) }
            pendingStop = nil
            // Set only after any earlier stop finished (or was abandoned), so its final chunk can't land in this record.
            recorder.onChunk = { data in try? history.appendAudio(data, to: id) }
            recorder.onLevel = { level in self.levelChanged(level) }
            recorder.onFailure = { self.recorderStoppedByItself() }
            await recorder.prepare()
            guard token == startToken else { return discard(record) }
            do {
                try await recorder.start()
            } catch {
                guard token == startToken else { return discard(record) }
                detachRecorder()
                discard(record)
                showChip(Strings.Message.microphoneUnavailable, for: 3)
                return
            }
            guard token == startToken else { return discard(record) }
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
            // The keyboard or the recorder went away while it was starting: stop right away.
            if !isActive(startSession) || recorderFailed { stopAndProcess() }
        }
    }

    private func detachRecorder() {
        recorder.onChunk = nil
        recorder.onLevel = nil
        recorder.onFailure = nil
    }

    /// Nothing more is being recorded: use what was said until now, and say so.
    private func recorderStoppedByItself() {
        recorderFailed = true
        if case .recording = mic { stopAndProcess() }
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
        currentRecordID = id
        timerTask?.cancel()
        timerTask = nil
        let stopSession = session
        let documentID = dictationDocument
        let cutShort = recorderFailed
        let elapsed = Date().timeIntervalSince(recordingStartedAt)
        mic = .processing
        let token = UUID()
        dictationToken = token
        // Read once: the level that cleans this dictation is the one the chip row will highlight.
        let settings = AppSettings.load(from: UserDefaults.appGroup ?? .standard)

        let stopTask = Task { try? await recorder.stop() }
        pendingStop = stopTask
        processingTask = Task {
            // A stop that never ends must not hold back what was already recorded.
            let stopped = await Self.wait(for: stopTask, timeout: Self.stopTimeout)
            let duration = (stopped ? await stopTask.value : nil) ?? elapsed
            // After a cancel the model may already be recording again; leave the recorder's callbacks alone.
            guard token == dictationToken else { return }
            detachRecorder()
            if duration < Self.minRecordingDuration || Self.audioSize(history.audioURL(for: id)) < Self.minAudioBytes {
                // Too short to contain speech: don't spend an API call (or a History entry) on it.
                try? history.delete(id: id)
                Self.claimed.remove(id)
                processingTask = nil
                currentRecordID = nil
                showChip(cutShort ? Strings.Message.microphoneStopped : Strings.Message.nothingHeard, for: cutShort ? 3 : 2)
                return
            }
            if var record = history.all().first(where: { $0.id == id }) {
                record.duration = duration
                record.status = .pending
                try? history.update(record)
            }
            let outcome = await makePipeline(history, settings: settings).process(id)
            Self.claimed.remove(id)

            // Cancelled meanwhile: the record is already deleted and the strip is idle; insert nothing.
            guard token == dictationToken, !Task.isCancelled else { return }
            processingTask = nil
            currentRecordID = nil
            guard isActive(stopSession) else {
                // Hidden or reopened elsewhere: never type into another field; the result is in History.
                mic = .idle
                return
            }
            switch outcome {
            case .insert(let text):
                guard let proxy, proxy.fieldID == documentID else {
                    // The user moved to another field while this was processing: never type there.
                    showChip(Strings.Message.savedToHistory, for: 2)
                    return
                }
                let inserted = TypingRules.textToInsert(dictated: text, before: proxy.documentContextBeforeInput)
                proxy.insertText(inserted)
                resetTypedRun() // dictated text isn't hand-typed
                dictated = fieldTakesWords ? text : nil
                offerRestyle(inserted: inserted, recordID: id, history: history, settings: settings,
                             documentID: documentID)
                mic = .idle
                if cutShort { showChip(Strings.Message.microphoneStoppedEarly, for: 4) }
                updateAutoCapitalization()
            case .nothing:
                showChip(Strings.Message.nothingHeard, for: 2)
            case .failed(let error):
                showChip(error.chipText, for: 3)
            }
        }
    }

    // MARK: - Cancel

    var canCancel: Bool {
        if isStarting { return true }
        return switch mic {
        case .recording, .processing: true
        default: false
        }
    }

    /// Abandons the current recording or in-flight processing: nothing is inserted and the record is deleted.
    func cancelDictation() {
        guard canCancel else { return }
        keyFeedback()
        if isStarting {
            cancelStart()
            return
        }
        dictationToken = UUID() // a response that races in is dropped by the token check
        timerTask?.cancel()
        timerTask = nil
        processingTask?.cancel()
        processingTask = nil
        let id = recordingID ?? currentRecordID
        recordingID = nil
        currentRecordID = nil
        detachRecorder()
        if case .recording = mic {
            pendingStop = Task { try? await recorder.stop() }
        }
        if let id {
            try? history?.delete(id: id)
            Self.claimed.remove(id)
        }
        mic = .idle
    }

    // MARK: - Re-style

    /// Remembers the dictation just inserted so the chip row can swap its style.
    private func offerRestyle(inserted: String, recordID: UUID, history: HistoryStore, settings: AppSettings,
                              documentID: UUID?) {
        guard let record = history.all().first(where: { $0.id == recordID }),
              let raw = record.raw, !raw.isEmpty else { return }
        let selected: DictationStyle?
        if record.rawMode || record.status == .rawOnly {
            selected = .raw
        } else {
            selected = settings.hasCustomPrompt ? nil : .level(settings.cleanupLevel)
        }
        restyleToken = UUID()
        var state = RestyleState(raw: raw, inserted: inserted, selected: selected, pending: nil, documentID: documentID)
        state.results[.raw] = LanguageCommand.parse(raw).text
        if let selected, let cleaned = record.cleaned, !cleaned.isEmpty { state.results[selected] = cleaned }
        restyle = state
        scheduleRestyleExpiry()
    }

    private func scheduleRestyleExpiry() {
        restyleExpiry?.cancel()
        restyleExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(Design.Time.restyleOffer)) } catch { return }
            self?.clearRestyle()
        }
    }

    /// Hides the chip row and drops any in-flight re-style result. The dictation is settled now: learn its words.
    private func clearRestyle() {
        if let dictated {
            self.dictated = nil
            Task { await WordSuggester.shared.learn(dictated, isComplete: true, isDictated: true) }
        }
        restyleToken = UUID()
        restyleTask?.cancel()
        restyleTask = nil
        restyleExpiry?.cancel()
        restyleExpiry = nil
        if restyle != nil { restyle = nil }
    }

    /// A chip was tapped: swap the inserted text for the same dictation in another style.
    func selectRestyle(_ style: DictationStyle) {
        guard let state = restyle, state.pending == nil, state.selected != style, mic == .idle else { return }
        keyFeedback()
        guard restyleTargetMatches() else {
            clearRestyle()
            showChip(Strings.Message.changedCannotReplace, for: 2)
            return
        }
        if let cached = state.results[style] {
            applyRestyle(cached, style: style)
            return
        }
        switch style {
        case .raw:
            applyRestyle(LanguageCommand.parse(state.raw).text, style: style)
        case .level(let level):
            guard let history else { return }
            restyle?.pending = style
            let token = UUID()
            restyleToken = token
            let startSession = session
            restyleTask = Task {
                do throws(DictationError) {
                    let text = try await makePipeline(history).restyle(rawTranscript: state.raw, level: level)
                    guard token == restyleToken, isActive(startSession) else { return }
                    applyRestyle(text, style: style)
                } catch {
                    guard token == restyleToken, isActive(startSession) else { return }
                    restyle?.pending = nil
                    showChip(error.chipText, for: 3) // the row returns afterwards; the text is untouched
                }
            }
        }
    }

    /// True while the cursor is still in the field the dictation was inserted into.
    private func restyleTargetMatches() -> Bool {
        guard let proxy, let state = restyle else { return false }
        return proxy.fieldID == state.documentID
    }

    /// How many characters to delete to replace the inserted dictation, or nil when the field no longer matches.
    private func restyleDeleteCount() -> Int? {
        guard let proxy, let state = restyle else { return nil }
        return TypingRules.restyleReplacement(before: proxy.documentContextBeforeInput, inserted: state.inserted,
                                              selected: proxy.selectedText)
    }

    /// Replaces the previously inserted text, but only if it is still exactly what precedes the cursor.
    private func applyRestyle(_ text: String, style: DictationStyle) {
        guard let proxy, var state = restyle else { return }
        guard restyleTargetMatches(), let deleteCount = restyleDeleteCount() else {
            clearRestyle()
            showChip(Strings.Message.changedCannotReplace, for: 2)
            return
        }
        let replacement = TypingRules.restyleReplacementText(text, inserted: state.inserted,
                                                             before: proxy.documentContextBeforeInput)
        isReplacing = true
        // Not `String.count`: see `TypingRules.deleteBackwardCount` (emoji = 1 call, Indic = 1 per scalar).
        for _ in 0..<deleteCount { proxy.deleteBackward() }
        proxy.insertText(replacement)
        isReplacing = false
        resetTypedRun()
        if dictated != nil { dictated = text }
        state.inserted = replacement
        state.selected = style
        state.pending = nil
        state.results[style] = text
        restyle = state
        scheduleRestyleExpiry()
        lastSpaceTap = nil
        updateAutoCapitalization()
    }

    // MARK: - Word suggestions

    /// The strip shows suggestions: something is typed, and no message, style chips or Undo needs the space.
    var showsSuggestions: Bool {
        guard isTyping, mode == .letters, !voiceMode, restyle == nil, proofread == nil else { return false }
        return switch mic {
        case .idle, .needsSetup: true
        case .recording, .processing, .error: false
        }
    }

    /// Looks up suggestions for the text before the cursor. Runs after the key that called it is done; a newer
    /// key cancels it.
    private func updateSuggestions() {
        suggestionTask?.cancel()
        guard swipe == nil else { return } // the swipe shows its own
        if let swiped {
            if isInPlace(swiped) {
                suggestedContext = nil
                suggestions = Array(swiped.alternatives.prefix(SuggestionRanker.limit))
                return
            }
            self.swiped = nil
        }
        guard isTyping else { return clearSuggestions() }
        suggestionTask = Task { [weak self] in
            guard let self, !Task.isCancelled, let proxy = self.proxy else { return }
            var before = proxy.documentContextBeforeInput ?? ""
            if before.isEmpty { before = self.typedRun.text } // some apps give nothing after a return
            guard !before.isEmpty, self.fieldTakesWords else {
                self.isTyping = false
                return self.clearSuggestions()
            }
            guard proxy.selectedText?.isEmpty ?? true else { return self.clearSuggestions() }
            let context = TypingContext(before: before, after: proxy.documentContextAfterInput)
            guard context != self.suggestedContext else { return }
            guard let words = await WordSuggester.shared.suggestions(for: context, after: before, Self.swipeWords),
                  !Task.isCancelled else { return }
            self.suggestedContext = context
            self.suggestions = words
        }
    }

    private func clearSuggestions() {
        suggestedContext = nil
        suggestions = []
    }

    /// A suggestion was tapped: it replaces the word being typed, with a space after it.
    func pickSuggestion(_ word: String) {
        guard let proxy, swipe == nil, !isReadingMessage, proxy.selectedText?.isEmpty ?? true else { return }
        if let swiped { return swap(swiped, for: word) }
        let after = proxy.documentContextAfterInput
        let context = TypingContext(before: proxy.documentContextBeforeInput, after: after)
        guard context.isWord else { return }
        keyFeedback(click: true)
        let addsSpace = after?.first?.isWhitespace != true
        let text = addsSpace ? word + " " : word
        isReplacing = true
        for _ in 0..<TypingRules.deleteBackwardCount(for: context.partial) { proxy.deleteBackward() }
        proxy.insertText(text)
        isReplacing = false
        noteTyped(text, deleting: context.partial.count)
        endsWithAutoSpace = addsSpace
        lastSpaceTap = nil
        showPage(0)
    }

    // MARK: - Swipe typing

    private struct Swipe {
        let decoder: SwipeDecoder
        let shift: ShiftState
        /// The text it goes after.
        let before: String
        /// The word before it, lowercased.
        let previous: String?
        /// Whether the strip showed suggestions before it.
        let wasTyping: Bool
        var path: [SIMD2<Float>] = []
        /// When the finger was at each point.
        var times: [TimeInterval] = []
        /// Finds the words so far; one at a time, always for the newest path.
        var preview: Task<Void, Never>?
    }

    private struct SwipedWord {
        /// Spaces that went in around it.
        let lead: String
        let tail: String
        /// Empty once backspace took it back; the alternatives stay on offer.
        var word: String
        /// Best first, in the word's capitals.
        var alternatives: [String]
        /// All the text before the cursor, right after the change.
        var before: String

        var inserted: String { word.isEmpty ? "" : lead + word + tail }
    }

    /// Mapped, not read: its pages don't count toward the keyboard's memory limit.
    private static let swipeWords = Bundle.main.url(forResource: "swipe-words", withExtension: "bin")
        .flatMap(SwipeWords.init(contentsOf:))

    /// A finger that starts on a letter now may swipe.
    var canSwipe: Bool {
        swipeTyping && page == 0 && mode == .letters && !voiceMode && fieldHoldsWriting && !isReadingMessage
            && !UIAccessibility.isVoiceOverRunning && Self.swipeWords != nil
    }

    /// `layout`: where the letters are, in the same coordinates as the path.
    func swipeBegan(on layout: SwipeLayout) {
        guard let words = Self.swipeWords else { return }
        suggestionTask?.cancel()
        let lead = Self.space(after: proxy?.documentContextBeforeInput)
        let before = (proxy?.documentContextBeforeInput ?? "") + lead
        // Right after "Hi." shift is still off: the space that starts a sentence comes with the word.
        let startsSentence = shift == .off && !lead.isEmpty && TypingRules.shouldAutoCapitalize(before: before)
            && proxy?.autocapitalizationType != UITextAutocapitalizationType.none
        swipe = Swipe(decoder: SwipeDecoder(words: words, layout: layout),
                      shift: startsSentence ? .once : TypingRules.shiftBeforeCharacter(shift, shiftHeld: shiftHeld),
                      before: before, previous: TypingContext(before: before).previous,
                      wasTyping: isTyping)
        if !isTyping { isTyping = true } // the strip makes room for the words
        suggestedContext = nil
        suggestions = []
        Task { swipeHabits = await WordSuggester.shared.swipeHabits(words) }
    }

    func swipeMoved(_ path: [SIMD2<Float>], _ times: [TimeInterval]) {
        swipe?.path = path
        swipe?.times = times
        previewSwipe()
    }

    /// Shows the words so far, again and again while the finger moves or rests: a pause can change the word too.
    private func previewSwipe() {
        guard var swipe, swipe.preview == nil, let last = swipe.path.last, let time = swipe.times.last else { return }
        let habits = swipeHabits, count = swipe.path.count
        let rest = ProcessInfo.processInfo.systemUptime - time // the clock of touches
        if rest > 0 {
            swipe.path.append(last)
            swipe.times.append(time + rest)
        }
        self.swipe?.preview = Task { [weak self, swipe] in
            let words = await Task.detached(priority: .userInitiated) { Self.words(for: swipe, habits) }.value
            guard let self, !Task.isCancelled else { return }
            self.suggestions = Array(words.prefix(SuggestionRanker.limit))
            do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
            self.swipe?.preview = nil
            if let newest = self.swipe, newest.path.count != count || rest < Self.longestRest { self.previewSwipe() }
        }
    }

    /// Nothing is typed.
    func swipeCancelled() {
        guard let swipe else { return }
        swipe.preview?.cancel()
        self.swipe = nil
        if isTyping != swipe.wasTyping { isTyping = swipe.wasTyping }
        updateSuggestions()
    }

    /// The finger lifted: types the likeliest word, with a space after it. Done at once, so a key tapped right
    /// after can't get in before it.
    func swipeEnded(_ path: [SIMD2<Float>], _ times: [TimeInterval]) {
        guard var swipe, let proxy, !isReadingMessage else { return swipeCancelled() }
        swipe.path = path
        swipe.times = times
        var words = Self.words(for: swipe, swipeHabits)
        guard !words.isEmpty else { return swipeCancelled() }
        swipe.preview?.cancel()
        self.swipe = nil
        clearRestyle()
        let new = SwipedWord(lead: Self.space(after: proxy.documentContextBeforeInput),
                             tail: proxy.documentContextAfterInput?.first?.isWhitespace == true ? "" : " ",
                             word: words.removeFirst(), alternatives: words, before: "")
        put(new, replacing: "")
    }

    /// Best first, in the capitals shift asks for.
    private nonisolated static func words(for swipe: Swipe, _ habits: WordSuggester.SwipeHabits) -> [String] {
        swipe.decoder.guesses(for: swipe.path, times: swipe.times, extras: habits.words,
                              bonus: SwipeDecoder.familiarity(after: swipe.previous, learned: habits.learned, own: habits.own,
                                                                      lean: habits.own?.lean(before: swipe.before) ?? 0))
            .map { guess in
                let word = habits.learned.written(guess.word)
                return switch swipe.shift {
                case .off: word
                case .once: word.contains(where: \.isUppercase) ? word : word.prefix(1).uppercased() + word.dropFirst()
                case .locked: word.uppercased()
                }
            }
    }

    /// The space a word needs after `before`, if any.
    private static func space(after before: String?) -> String {
        TypingRules.textToInsert(dictated: "a", before: before).hasPrefix(" ") ? " " : ""
    }

    private func put(_ new: SwipedWord, replacing old: String) {
        guard let proxy else { return }
        isReplacing = true
        for _ in 0..<TypingRules.deleteBackwardCount(for: old) { proxy.deleteBackward() }
        if !new.inserted.isEmpty { proxy.insertText(new.inserted) }
        isReplacing = false
        noteTyped(new.inserted, deleting: old.count)
        endsWithAutoSpace = !new.inserted.isEmpty && !new.tail.isEmpty
        lastSpaceTap = nil
        swiped = new
        swiped?.before = proxy.documentContextBeforeInput ?? ""
        updateSuggestions()
        if !new.inserted.isEmpty { shiftAfterCharacter() }
        updateAutoCapitalization()
    }

    /// Nothing changed since the word went in (or was taken back).
    private func isInPlace(_ swiped: SwipedWord) -> Bool {
        (proxy?.documentContextBeforeInput ?? "") == swiped.before
    }

    /// Another word was meant. The one it replaces takes its place in the bar.
    private func swap(_ old: SwipedWord, for word: String) {
        guard isInPlace(old) else { return updateSuggestions() }
        keyFeedback(click: true)
        var new = old
        new.word = word
        new.alternatives = old.alternatives.map { $0 == word ? old.word : $0 }.filter { !$0.isEmpty }
        put(new, replacing: old.inserted)
    }

    /// Backspace right after a swipe removes the whole word. False when there is none.
    private func takeBackSwipe() -> Bool {
        guard let old = swiped, !old.word.isEmpty, isInPlace(old), !hasSelection else { return false }
        var new = old
        new.word = ""
        put(new, replacing: old.inserted)
        return true
    }

    /// False for fields that hold something other than writing.
    private static func holdsWriting(_ traits: any UITextDocumentProxy) -> Bool {
        if traits.isSecureTextEntry == true { return false }
        switch traits.keyboardType ?? .default {
        case .default, .twitter, .webSearch, .asciiCapable, .namePhonePad: break
        default: return false
        }
        guard let type = traits.textContentType ?? nil else { return true }
        let isPrivate: [UITextContentType] = [
            .password, .newPassword, .oneTimeCode, .username, .emailAddress, .telephoneNumber, .URL,
            .creditCardNumber, .creditCardSecurityCode, .creditCardExpiration, .creditCardName,
            .fullStreetAddress, .streetAddressLine1, .streetAddressLine2, .postalCode, .birthdate,
        ]
        return !isPrivate.contains(type)
    }

    private static func isPassword(_ traits: any UITextDocumentProxy) -> Bool {
        if traits.isSecureTextEntry == true { return true }
        let type = traits.textContentType ?? nil
        return type == .password || type == .newPassword
    }

    // MARK: - Fix typos

    /// Mirrors a keyboard edit into `typedRun`, drops any Undo offer, and refreshes whether "Fix typos" shows.
    private func noteTyped(_ inserted: String, deleting: Int = 0) {
        if proofread != nil { cancelProofread() }
        swiped = nil
        if typedRun.text.isEmpty, !inserted.isEmpty { typedRunDocument = proxy?.fieldID }
        if deleting > 0 { typedRun.deleteBackward(deleting) }
        if !inserted.isEmpty {
            let before = typedRun.text.isEmpty ? proxy?.documentContextBeforeInput?.dropLast(inserted.count).last : nil
            typedRun.insert(inserted, after: before)
        }
        updateCanProofread()
        endsWithAutoSpace = false
        if !isTyping { isTyping = true }
        updateSuggestions()
    }

    /// Forgets the typed run, after learning its words. `stillTyping`: the cursor only moved.
    private func resetTypedRun(stillTyping: Bool = false) {
        if fieldTakesWords, !typedRun.text.isEmpty {
            let text = typedRun.wholeWords
            // An empty field means the message was sent, so its last word was finished.
            let isComplete = proxy?.documentContextBeforeInput?.isEmpty ?? true
            Task { await WordSuggester.shared.learn(text, isComplete: isComplete) }
        }
        endsWithAutoSpace = false
        swiped = nil
        if isTyping, !stillTyping { isTyping = false }
        updateSuggestions()
        typedRun.reset()
        typedRunDocument = nil
        updateCanProofread()
    }

    /// "Fix typos" is on whenever the field has words in it. Runs on every keystroke, so the field is only read
    /// when nothing was typed by hand, and the value is only assigned when it changes.
    private func updateCanProofread() {
        let can = proofread == nil && fieldHoldsWriting
            && (MessageToFix.isWorthFixing(typedRun.text)
                || MessageToFix.isWorthFixing(proxy?.documentContextBeforeInput ?? "")
                || MessageToFix.isWorthFixing(proxy?.documentContextAfterInput ?? ""))
        if canProofread != can { canProofread = can }
    }

    /// True while the text before the cursor in the same field still ends with the typed run.
    private func typedRunStillMatches() -> Bool {
        guard let proxy, proxy.fieldID == typedRunDocument else { return false }
        return TypingRules.restyleReplacement(before: proxy.documentContextBeforeInput, inserted: typedRun.text,
                                              selected: proxy.selectedText) != nil
    }

    private var fieldPlace: FieldPlace {
        FieldPlace(documentID: proxy?.fieldID, before: proxy?.documentContextBeforeInput ?? "",
                   after: proxy?.documentContextAfterInput ?? "")
    }

    private var hasSelection: Bool { !(proxy?.selectedText?.isEmpty ?? true) }

    /// Drops an in-flight fix and any Undo offer (the text is left as it is).
    private func cancelProofread() {
        proofreadToken = UUID()
        proofreadTask?.cancel()
        proofreadTask = nil
        if proofread != nil { proofread = nil }
        updateCanProofread()
    }

    /// "Fix typos" tapped: proofread the whole message and replace it in place.
    func fixTypos() {
        guard canProofread, proofread == nil, !isReadingMessage, mic == .idle, restyle?.pending == nil else { return }
        keyFeedback()
        guard !hasSelection else { return showChip(Strings.Message.deselectFirst, for: 2) }
        clearRestyle()
        let token = UUID()
        proofreadToken = token
        proofread = .fixing
        updateCanProofread()
        let startSession = session
        proofreadTask = Task {
            let message = await readMessage()
            guard token == proofreadToken, isActive(startSession) else { return }
            guard MessageToFix.isWorthFixing(message) else { return endProofread(Strings.Message.nothingToFix, for: 2) }
            let place = fieldPlace
            do throws(DictationError) {
                let fixed = try await OpenAIClient(secrets: KeychainStore.shared()).proofread(TypedRun(message).core)
                guard token == proofreadToken, isActive(startSession) else { return }
                await finishProofread(message, fixed: fixed, place: place, token: token)
            } catch {
                guard token == proofreadToken, isActive(startSession) else { return }
                endProofread(Self.proofreadErrorText(error), for: 3)
            }
        }
    }

    /// The whole message, with the cursor left at its end; or, where the app doesn't allow that, what is shown.
    private func readMessage() async -> String {
        guard let proxy else { return "" }
        isReplacing = true
        isReadingMessage = true
        let message = await MessageToFix.read(ProxyCursor(proxy: proxy))
        isReplacing = false
        isReadingMessage = false
        // The cursor may have moved off the typed run.
        if !typedRun.text.isEmpty, !typedRunStillMatches() { resetTypedRun(stillTyping: true) }
        return message ?? MessageToFix.visiblePart(proxy.documentContextBeforeInput ?? "")
    }

    /// Back to idle with a message; the text is as it was.
    private func endProofread(_ chip: String, for seconds: Double) {
        cancelProofread()
        showChip(chip, for: seconds)
    }

    private func finishProofread(_ message: String, fixed: String, place: FieldPlace, token: UUID) async {
        let original = TypedRun(message)
        let fixedCore = fixed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard fixedCore != original.core else { return endProofread(Strings.Message.looksGood, for: 1.5) }
        guard ProofreadPrompt.isPlausible(original: original.core, fixed: fixedCore) else {
            return endProofread(Strings.Message.cannotFix, for: 2)
        }
        let replacement = original.replacement(fixed: fixedCore)
        // Only hand-typed words are learned, so the run is kept only if it is the whole message.
        let isHandTyped = typedRun.text == message
        guard let newPlace = await replace(message, with: replacement, at: place) else {
            guard token == proofreadToken else { return }
            return endProofread(Strings.Message.changedCannotFix, for: 2)
        }
        setTypedRun(isHandTyped ? replacement : "")
        guard token == proofreadToken else { return }
        proofreadTask = nil
        undoSettlesBy = Date().addingTimeInterval(0.5 + Double(message.count) / 500) // slower with more to replace
        proofread = .undo(original: message, fixed: replacement, at: newPlace)
        updateCanProofread()
    }

    private func setTypedRun(_ text: String) {
        typedRun = TypedRun(text)
        typedRunDocument = text.isEmpty ? nil : proxy?.fieldID
        endsWithAutoSpace = false
    }

    /// "Undo" tapped: put back exactly what was there.
    func undoProofread() {
        guard case .undo(let original, let fixed, let place) = proofread, !isReadingMessage else { return }
        keyFeedback()
        let wasHandTyped = typedRun.text == fixed
        Task {
            guard await replace(fixed, with: original, at: place) != nil else {
                return endProofread(Strings.Message.changedCannotUndo, for: 2)
            }
            setTypedRun(wasHandTyped ? original : "")
            cancelProofread()
            updateSuggestions()
        }
    }

    /// Changes `old`, which ended at the cursor when it was at `place`, into `new`. Nil, with nothing changed, if the
    /// cursor or the text isn't as it was; otherwise the new place.
    private func replace(_ old: String, with new: String, at place: FieldPlace) async -> FieldPlace? {
        guard let proxy, fieldPlace == place, !hasSelection else { return nil }
        let edit = MessageToFix.edit(from: old, to: new)
        isReplacing = true
        isReadingMessage = true
        for _ in 0..<edit.deleteCount { proxy.deleteBackward() }
        if !edit.insert.isEmpty { proxy.insertText(edit.insert) }
        await ProxyCursor(proxy: proxy).settle(steadyFor: 8)
        isReplacing = false
        isReadingMessage = false
        lastSpaceTap = nil
        updateAutoCapitalization()
        return fieldPlace
    }

    /// The text field's cursor for `MessageToFix`.
    private struct ProxyCursor: FieldCursor {
        let proxy: any UITextDocumentProxy

        var before: String? { proxy.documentContextBeforeInput }
        var after: String? { proxy.documentContextAfterInput }

        func move(by offset: Int) async -> Bool {
            let old = [before, after]
            proxy.adjustTextPosition(byCharacterOffset: offset)
            return await settle(from: old)
        }

        /// The proxy first guesses, then shows what the app really has (about 10 ms later). So wait until it has been
        /// `steadyFor` reads the same, 10 ms apart, and give a change from `old` 120 ms to appear.
        @discardableResult func settle(from old: [String?]? = nil, steadyFor: Int = 3) async -> Bool {
            var last = [before, after]
            var steady = 0
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(10))
                let now = [before, after]
                steady = now == last ? steady + 1 : 0
                last = now
                if steady >= (now == old ? 12 : steadyFor) { break }
            }
            return last != old
        }
    }

    private static func proofreadErrorText(_ error: DictationError) -> String {
        switch error {
        case .network: Strings.Message.offline
        case .timeout: Strings.Message.slow
        case .server: Strings.Message.error
        case .noCredit: Strings.Message.noCredit
        case .spendLimit: Strings.Message.spendLimit
        case .busy: Strings.Message.busy
        default: error.chipText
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

    /// The recorder never started: remove the record and its audio from History.
    private func discard(_ record: DictationRecord) {
        try? history?.delete(id: record.id)
        Self.claimed.remove(record.id)
    }

    private static func audioSize(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }

    /// Waits for `task` up to `timeout`; true if it finished in time. The task itself is left running either way.
    private static func wait(for task: Task<TimeInterval?, Never>, timeout: Duration) async -> Bool {
        let race = Race()
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            Task { @MainActor in
                _ = await task.value
                if race.finish() { continuation.resume(returning: true) }
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                if race.finish() { continuation.resume(returning: false) }
            }
        }
    }

    /// First-caller-wins flag for `wait(for:timeout:)`.
    @MainActor private final class Race {
        private var done = false
        func finish() -> Bool {
            guard !done else { return false }
            done = true
            return true
        }
    }

    private func makePipeline(_ history: HistoryStore,
                              settings: AppSettings = AppSettings.load(from: UserDefaults.appGroup ?? .standard)) -> DictationPipeline {
        DictationPipeline(client: OpenAIClient(secrets: KeychainStore.shared()),
                          history: history,
                          settings: settings)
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

private extension UITextDocumentProxy {
    /// `documentIdentifier`, which UIKit declares as never nil but leaves nil for a moment while the field changes.
    /// Reading it then would crash the keyboard.
    var fieldID: UUID? {
        perform(#selector(getter: UITextDocumentProxy.documentIdentifier))?.takeUnretainedValue() as? UUID
    }
}

#if PICTURES
extension KeyboardModel {
    /// `content` in `shared/pictures/scenes.json`.
    struct SceneContent: Decodable {
        let suggestions: [String], error: String, emojiSearch: String, emojiSearchEmpty: String, voiceSeconds: Int
        let clipboardFavourites: [String], clipboardRecent: [String], clipboardEdit: String
    }

    /// Puts the keyboard into a scene of `shared/pictures/scenes.json`, without a text field, recorder, clipboard or network.
    func stage(_ scene: String, _ content: SceneContent) {
        chipTask?.cancel()
        mic = .idle
        cleanupLevel = .balanced
        hasCustomPrompt = false
        shift = .off
        emojiHistory = EmojiHistory()
        switch scene {
        case "keys-light", "keys-dark": break
        case "keys-shift": shift = .once
        case "symbols": page = 1
        case "symbols-more": page = 2
        case "suggestions":
            isTyping = true
            suggestions = content.suggestions
        case "fix-offered": canProofread = true
        case "fix-undo": proofread = .undo(original: "", fixed: "", at: FieldPlace(documentID: nil, before: "", after: ""))
        case "restyle": restyle = RestyleState(raw: "", inserted: "", selected: .level(.balanced), documentID: nil)
        case "error": mic = .error(content.error)
        case "voice-starting":
            isStarting = true
            voiceMode = true
        case "voice-listening", "voice-listening-dark":
            levels = Array(repeating: 0.08, count: Self.levelCount)
            mic = .recording(seconds: content.voiceSeconds, level: 0.08, raw: false)
            voiceMode = true
        case "voice-writing":
            mic = .processing
            voiceMode = true
        case "voice-done":
            restyle = RestyleState(raw: "", inserted: "", selected: .level(.balanced), documentID: nil)
            voiceMode = true
        case "emoji-panel": mode = .emoji
        case "emoji-search", "emoji-search-empty":
            mode = .emojiSearch
            emojiQuery = scene == "emoji-search" ? content.emojiSearch : content.emojiSearchEmpty
        case "clipboard", "clipboard-dark", "clipboard-hold":
            clips.stage(isOn: true, favourites: content.clipboardFavourites, recent: content.clipboardRecent)
            mode = .clipboard
        case "clipboard-edit":
            draft = ClipDraft(id: UUID(), text: content.clipboardEdit)
            mode = .clipEdit
        case "clipboard-off", "clipboard-empty":
            clips.stage(isOn: scene == "clipboard-empty", favourites: [], recent: [])
            mode = .clipboard
        default: preconditionFailure("no such scene: \(scene)")
        }
        onKeyStateChange?()
    }
}
#endif
