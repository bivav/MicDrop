import AVFAudio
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

    /// What can be chosen in the row after a dictation, or for typed text, and on the pill: the same three.
    typealias Way = WritingStyle

    /// The last inserted dictation, or what was typed by hand, for as long as the row is there.
    struct RestyleState: Equatable {
        /// The words as they were said, and as they were written first.
        let raw: String
        let written: String
        /// "… in Nepali" or "… in Hindi" was said at the end, or it is always one language: so is what the row writes.
        var script: OutputScript?
        /// They were heard in other letters, and nobody has spelled them in English ones yet but the rules.
        var heard: LanguageCommand.Parsed?
        /// How they were written first. Nil for typed text: nobody wrote that but the user.
        var first: Way?
        /// Exactly what is in the text field (after `TypingRules.textToInsert`), until `message` is known.
        var inserted: String
        var way: Way?
        /// The message is being changed.
        var isWorking = false
        /// Once something was rewritten.
        var message: RewrittenMessage?
        /// What was written for Balanced, and for Polish, there each one a step further. Coming back to one shows its last. Only here,
        /// and gone with the row.
        var versions: [Way: [String]] = [:]
        /// The star opened the row for text that was typed by hand: where the cursor is, until `message` is known. There
        /// Raw is the text as it was typed.
        var typedAt: FieldPlace?
        var isTyped: Bool { typedAt != nil }
        /// The field `inserted` went into; only that same field is changed.
        let documentID: UUID?
    }

    /// The whole message, as it is in the text field.
    struct RewrittenMessage: Equatable {
        /// The message as it was read, and which of its words were dictated.
        struct Said: Equatable {
            let message: String, inserted: String, before: String, after: String
            /// The message with other words for the dictation. As it was when it isn't clear where that is.
            func written(as text: String) -> String { TypingRules.message(message, changing: inserted, to: text, before: before, after: after) }
        }

        var text: String
        let said: Said
        /// The same with the dictation as it was said.
        let raw: String
        /// The same as it was written first: where the others start.
        let start: String
        /// Only the user's keys wrote it: its words are learned, as they are in the end.
        let isHandTyped: Bool
        var place: FieldPlace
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
        didSet {
            guard oldValue != draft else { return }
            let canBeSaved = draft?.canBeSaved ?? true
            if canSaveDraft != canBeSaved { canSaveDraft = canBeSaved }
            onDraftChange?()
        }
    }
    /// There is more than space in it.
    private(set) var canSaveDraft = true
    @ObservationIgnored var onDraftChange: (@MainActor () -> Void)?
    @ObservationIgnored let clips: Clips
    /// There is no clipboard button in password boxes.
    private(set) var hasClipboard = true
    @ObservationIgnored private(set) lazy var emojiHistory = EmojiHistory.load(from: UserDefaults.appGroup ?? .standard)
    /// True when the field has words in it that Fix can correct and the star can polish.
    private(set) var canProofread = false
    /// Something was typed in this field and is still there: the strip shows suggestions instead of the pill.
    private var isTyping = false
    /// Best first. Not observed: the suggestion bar's labels update from `onSuggestionsChange`.
    @ObservationIgnored private(set) var suggestions: [String] = [] {
        didSet { if oldValue != suggestions { onSuggestionsChange?(suggestions) } }
    }
    @ObservationIgnored var onSuggestionsChange: (@MainActor ([String]) -> Void)?
    /// Fix is correcting the message. Then nothing else does: not the star, not Undo.
    private(set) var isFixing = false
    /// Non-nil while the row for the last dictation or for typed text is there.
    private(set) var restyle: RestyleState?
    /// The three dots are open: Fix, Clipboard, Undo, Redo and the language.
    private(set) var isMenuOpen = false {
        didSet { if isMenuOpen != oldValue { isMenuOpen ? onMenuOpen?() : onMenuClose?() } }
    }
    @ObservationIgnored var onMenuOpen: (@MainActor () -> Void)?
    /// It begins to close.
    @ObservationIgnored var onMenuClose: (@MainActor () -> Void)?
    /// The menu is drawn in place of the dots: until it has closed.
    var showsMenu = false
    /// Only kept up to date while the menu is open.
    private(set) var canUndo = false
    private(set) var canRedo = false
    /// How the next dictation is written: what was chosen last, in the row, on the pill or in the app. The pill shows it.
    /// With Raw, words are typed while they are said.
    private(set) var style = WritingStyle.default
    /// What every dictation is written in: chosen behind the three dots or in Settings. Nil: in the language it is said in.
    private(set) var writesIn: WritingLanguage?
    /// The keyboard opens as only its bar, with Return and Delete in it. For who only talks.
    private(set) var isWithoutKeys = false
    /// Its first button brought all the keys, until it is tapped again or the keyboard closes.
    private(set) var hasKeysOpen = false
    /// Only the bar is there.
    var isBare: Bool { isWithoutKeys && !hasKeysOpen }
    @ObservationIgnored var onKeysOpen: (@MainActor () -> Void)?
    @ObservationIgnored private var swipeTyping = true

    /// Whether it listens by itself just now, and hears somebody talk.
    private(set) var ownListening = ByItself.State.off
    /// It listened by itself until the mic was tapped: Mochi drops, as after every dictation.
    private(set) var isTappedOff = false
    /// The microphone is on, but only for a whistle.
    private(set) var hearsWhistles = false
    /// So many sentences are being written, while it may already listen to the next one.
    private(set) var sentences = 0

    // Key state is not observed by SwiftUI: the UIKit key grid redraws from `onKeyStateChange`, which fires
    // only when one of these values actually changes (never for a keystroke that leaves them as they were).
    @ObservationIgnored private(set) var shift: ShiftState = .off
    /// 0 letters, 1 symbols, 2 more symbols.
    @ObservationIgnored private(set) var page = 0
    /// Nil until the keyboard has opened in a field.
    @ObservationIgnored private var fieldIsNumeric: Bool?
    /// Observed, unlike the others: without keys it is in the bar.
    private(set) var showsGlobe = true
    @ObservationIgnored private(set) var returnLabel = Strings.Key.returnKey
    /// Called synchronously after any key-state value above changes.
    @ObservationIgnored var onKeyStateChange: (@MainActor () -> Void)?
    /// How strongly somebody spoke in the last moments (0...1), oldest first, for the wave.
    private(set) var levels: [Float] = Array(repeating: 0, count: KeyboardModel.levelCount)
    @ObservationIgnored private var meter = VoiceMeter()

    @ObservationIgnored weak var host: (any KeyboardHost)?

    // MARK: - Private state

    private static let levelCount = 12
    private static let doubleTapShiftWindow = Design.Time.doubleTapShift
    private static let doubleSpaceWindow = Design.Time.doubleSpace
    /// Holding delete goes on over so many empty lines that the app doesn't show. At the start of a text it looks the same.
    private static let mostUnseenDeletes = 20 // not in shared/design: Android always shows them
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

    /// What came of a dictation whose keyboard was closed meanwhile, until one is open to say it. iOS makes a new model each time.
    private static var untold: (text: String, seconds: Double)?
    /// The one on the screen.
    private static weak var open: KeyboardModel?

    @ObservationIgnored private let recorder: WebAudioRecorder
    @ObservationIgnored private let history: HistoryStore?
    /// One generator, kept prepared so each key's haptic fires without warm-up latency.
    @ObservationIgnored private lazy var haptic = UIImpactFeedbackGenerator(style: .light)
    /// The Mac's sound of the mic drop. A test counts it.
    @ObservationIgnored var playThud: @MainActor () -> Void = Thud.play

    @ObservationIgnored private var recordingID: UUID?
    /// The field the user began dictating into; the result is only typed into that same field.
    @ObservationIgnored private var dictationDocument: UUID?
    /// The recorder stopped by itself.
    @ObservationIgnored private var recorderFailed = false
    /// The latest recorder stop; a new recording waits for it so it can't be stopped by a stale cancel.
    @ObservationIgnored private var pendingStop: Task<TimeInterval?, Never>?
    /// The record being transcribed/cleaned (set between stop and outcome).
    @ObservationIgnored private var currentRecordID: UUID?
    /// From the mic tap until the recorder runs. The strip shows it, so it never looks like listening before it is.
    private(set) var isStarting = false
    /// Mochi is there in place of the mic, or on its way out.
    var showsMochi = false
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
    /// True while the keyboard is replacing text in the field, so its own deletes don't look like a user edit.
    @ObservationIgnored private var isReplacing = false
    /// What the user typed by hand since the last dictation/field change (see `TypedRun`).
    @ObservationIgnored private(set) var typedRun = TypedRun()
    /// The field `typedRun` was typed into.
    @ObservationIgnored private var typedRunDocument: UUID?
    /// What was typed, deleted, dictated and rewritten in `editsField`. Never of a password.
    @ObservationIgnored private var edits = EditHistory()
    @ObservationIgnored private var editsField: UUID?
    /// The row before and after a step of `edits`, by its number, while the row is there.
    @ObservationIgnored private var rowSteps: [UUID: (before: RestyleState, after: RestyleState?)] = [:]
    @ObservationIgnored private var undoTask: Task<Void, Never>?
    /// The last tap on the star, or on an option in the row.
    @ObservationIgnored private var rowTouchedAt = ContinuousClock.now - .seconds(1)
    /// The star is stepping the cursor through the message (a moment): a key now would land in the wrong place.
    @ObservationIgnored private var isReadingMessage = false
    /// Until then, a slow app may still be catching up with a new text.
    @ObservationIgnored private var settlesBy = Date.distantPast
    @ObservationIgnored private var suggestionTask: Task<Void, Never>?
    /// What `suggestions` are for.
    @ObservationIgnored private var suggestedContext: TypingContext?
    /// The field holds ordinary writing, not a password, code, email...: words are suggested and learned.
    @ObservationIgnored private var fieldTakesWords = true
    /// The field holds a message, whatever its autocorrection setting: the star works in it.
    @ObservationIgnored private var fieldHoldsWriting = true
    /// The space before the cursor came with a picked suggestion.
    @ObservationIgnored private var endsWithAutoSpace = false
    /// The swipe under way.
    @ObservationIgnored private var swipe: Swipe?
    /// The word just swiped, while it can still be swapped or taken back.
    @ObservationIgnored private var swiped: SwipedWord?
    /// While Raw is said.
    @ObservationIgnored var live: LiveTyping?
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
    @ObservationIgnored private(set) var session = 0
    @ObservationIgnored private var isVisible = false

    @ObservationIgnored private var listensByItself = false
    @ObservationIgnored private var whistlePressesReturn = false
    /// Nil until it is needed: only with one of the two turned on.
    @ObservationIgnored private var byItself: ByItself?
    /// The user dropped the mic: it stays off in every box, for a whistle too, until a tap calls it back.
    @ObservationIgnored private var isDropped = false {
        didSet { if isDropped != oldValue { AppSettings.setMicDropped(isDropped, in: UserDefaults.appGroup ?? .standard) } }
    }
    /// Why it doesn't listen by itself, though it could. Until the next box, or a tap on the mic.
    @ObservationIgnored private var rest: Rest?
    private enum Rest { case typed, quiet, ended }
    @ObservationIgnored private var watch: Task<Void, Never>?
    /// The box it listens in.
    @ObservationIgnored private var ownBox: UUID?
    /// When it began to listen by itself, when somebody was last heard, and the last key.
    @ObservationIgnored private var ownStart = ContinuousClock.now
    @ObservationIgnored private var quietSince = ContinuousClock.now
    @ObservationIgnored private var touchedAt = ContinuousClock.now
    @ObservationIgnored private var deletedAt = ContinuousClock.now
    /// Whether the box was empty when it was last looked at.
    @ObservationIgnored private var wasEmpty = true
    /// The user tapped the mic: then it listens also while something plays.
    @ObservationIgnored private var isAsked = false
    /// The sentences that are being written, and the last of them: each waits for the one before.
    @ObservationIgnored private var written: [UUID: Task<PipelineOutcome, Never>] = [:]
    @ObservationIgnored private var lastSentence: Task<Void, Never>?
    /// So many didn't get into their box.
    @ObservationIgnored private var lost = 0
    /// Changes with ✕: what comes back later is dropped.
    @ObservationIgnored private var ownToken = UUID()
    /// Another app plays something, which the microphone could stop. A test says so itself.
    @ObservationIgnored var othersPlay: @MainActor () -> Bool = { AVAudioSession.sharedInstance().isOtherAudioPlaying }
    @ObservationIgnored var newByItself: @MainActor (WebAudioRecorder, HistoryStore) -> ByItself = { ByItself(source: $0, history: $1) }
    /// How long nobody may talk before the microphone goes off, and for a whistle how long no key may be touched.
    @ObservationIgnored var patience = Duration.seconds(30)
    @ObservationIgnored var whistlePatience = Duration.seconds(60)
    /// How long an app has to send the message, or to show the new line.
    @ObservationIgnored var lineShows = Duration.seconds(0.6)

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
        Self.open = self
        if let host, let dir = Self.appGroupDirectory {
            try? SetupStatus(fullAccess: host.hasFullAccess).merged(into: dir)
        }
        readSettings()
        evaluateSetup()
        fieldIsNumeric = nil
        textDidChange()
        clips.opened(hasFullAccess: host?.hasFullAccess == true)
        recoverPending()
        sayWhatIsUntold()
    }

    /// Also before the bar is made, or it would first show the default and then move on to what was chosen.
    func readSettings() {
        let loaded = AppSettings.load(from: UserDefaults.appGroup ?? .standard)
        style = loaded.style
        writesIn = loaded.writesIn
        swipeTyping = loaded.swipeTyping
        if isWithoutKeys != loaded.withoutKeys { isWithoutKeys = loaded.withoutKeys }
        listensByItself = loaded.listensByItself
        whistlePressesReturn = loaded.whistlePressesReturn
        isDropped = AppSettings.isMicDropped(in: UserDefaults.appGroup ?? .standard)
    }

    func didAppear() {
        Task { await recorder.prepare() }
        watchTheBox()
        guard host?.hasFullAccess == true else { return }
        haptic.prepare()
        #if DEBUG && targetEnvironment(simulator)
        if TryOut.isOn { return }
        #endif
        // Warm up DNS/TLS to OpenAI so the first upload starts faster; the response is ignored.
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 5
        Task { _ = try? await URLSession.openAI.data(for: request) }
    }

    func willDisappear() {
        isVisible = false
        stopWatching()
        if Self.open === self { Self.open = nil }
        mode = .letters // always reopen on the keys
        clips.closed()
        closeMenu()
        hasKeysOpen = false
        clearRestyle()
        resetTypedRun()
        edits = EditHistory()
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
        if !isReplacing, let state = restyle, !stillThere(state) { clearRestyle() }
        if !isReplacing, !typedRun.text.isEmpty, !typedRunStillMatches() {
            // The cursor moved or the field changed under us: the mirror no longer describes what's there.
            resetTypedRun(stillTyping: proxy.fieldID == typedRunDocument)
        }
        openOnItsKeys(proxy)
        // After the reset, which learns from what was typed in the field as it was.
        fieldHoldsWriting = Self.holdsWriting(proxy)
        fieldTakesWords = fieldHoldsWriting && proxy.autocorrectionType != .no
        let isPassword = Self.isPassword(proxy)
        if hasClipboard == isPassword { hasClipboard = !isPassword }
        if isPassword, mode == .clipboard || draft != nil { showLetters(leavingDraft: true) }
        updateCanProofread()
        if !isReplacing { updateSuggestions() }
        updateMenu()
        updateAutoCapitalization()
        look()
    }

    /// A field for numbers opens on the numbers, and the next one for writing on the letters. iOS also tells of every key
    /// typed, and then the page stays where the user put it.
    private func openOnItsKeys(_ traits: any UITextDocumentProxy) {
        let isNumeric = Self.isNumeric(traits)
        guard fieldIsNumeric != isNumeric else { return }
        fieldIsNumeric = isNumeric
        if draft == nil, mode != .emojiSearch { set(\.page, isNumeric ? 1 : 0) } // else the keys type somewhere else
    }

    private static func isNumeric(_ traits: any UITextDocumentProxy) -> Bool {
        switch traits.keyboardType ?? .default {
        case .numberPad, .decimalPad, .asciiCapableNumberPad, .phonePad, .numbersAndPunctuation: true
        default: false
        }
    }

    /// The view controller reports whether the system needs a globe key.
    func setShowsGlobe(_ shows: Bool) { set(\.showsGlobe, shows) }

    /// Assigns a key-state value only when it differs, then tells the key grid once.
    private func set<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<KeyboardModel, Value>, _ value: Value) {
        guard self[keyPath: keyPath] != value else { return }
        self[keyPath: keyPath] = value
        onKeyStateChange?()
    }

    func setStyle(_ new: WritingStyle) {
        guard style != new else { return }
        style = new
        save(\.style, new)
    }

    /// The last row behind the three dots. The next dictation reads it.
    func write(in language: WritingLanguage?) {
        keyFeedback(click: true)
        closeMenu()
        guard writesIn != language else { return }
        writesIn = language
        save(\.writesIn, language)
    }

    /// Only this one: the app may have changed the others.
    private func save<Value>(_ path: WritableKeyPath<AppSettings, Value>, _ new: Value) {
        let defaults = UserDefaults.appGroup ?? .standard
        var settings = AppSettings.load(from: defaults)
        settings[keyPath: path] = new
        settings.save(to: defaults)
    }

    /// The pill: Raw → Balanced → Polish. A dictation reads it when it ends. One that is already running can't become Raw, and one
    /// that is starting may be Raw and stay it.
    func nextStyle() {
        guard !isStarting else { return }
        setStyle(style.next(withRaw: !canCancel))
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

    /// The mic lands on the keys. `power`: 0...1, and 1 is the first time: the bounce is in that sound.
    func thud(_ power: Double) {
        guard host?.hasFullAccess == true else { return }
        if power == 1 { playThud() }
        haptic.impactOccurred(intensity: power)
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
            change(deleting: 1, inserting: text)
            noteTyped(text, deleting: 1)
        } else {
            change(inserting: text)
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
            change(deleting: 1, inserting: ". ")
            noteTyped(". ", deleting: 1)
            lastSpaceTap = nil
        } else {
            change(inserting: " ")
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
        change(inserting: "\n")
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
        change(deleting: 1, as: .deleting)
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
        change(deleting: count, as: .deleting)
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
            var unseen = 0
            do {
                try await Task.sleep(for: .seconds(0.4))
                while !Task.isCancelled {
                    // Nothing left before the cursor: stop rather than keep firing deletes.
                    guard let self, self.hasTextToDelete else { return }
                    unseen = self.showsTextToDelete ? 0 : unseen + 1
                    guard unseen <= Self.mostUnseenDeletes else { return }
                    if ContinuousClock.now - start >= .seconds(1.5) { self.deleteWord() } else { self.backspace() }
                    try await Task.sleep(for: .seconds(0.08))
                }
            } catch {}
        }
    }

    private var hasTextToDelete: Bool {
        if mode == .emojiSearch { return !emojiQuery.isEmpty }
        if let draft { return !draft.before.isEmpty }
        return showsTextToDelete || proxy?.hasText == true
    }

    /// False at the start of the text, and in some apps after a return too, though there is more.
    private var showsTextToDelete: Bool { mode == .emojiSearch || draft != nil || proxy?.documentContextBeforeInput != "" }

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
    func searchEmoji() { if offersSearch { mode = .emojiSearch } }

    /// It takes the place of the strip, which must stay while a dictation runs: it shows that it listens.
    var offersSearch: Bool { draft == nil && !canCancel }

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

    // MARK: - Without keys

    /// The bar has the button for them. The clipboard has its own way back in that place.
    var offersKeys: Bool { isWithoutKeys && (mode == .letters || mode == .emoji) && draft == nil }

    /// The first button of a keyboard without keys. With the emoji open it puts those away too.
    func tapKeys() {
        guard offersKeys else { return }
        keyFeedback(click: true)
        closeMenu()
        guard mode == .emoji else { return showKeys(!hasKeysOpen) }
        hasKeysOpen = false // first, so that the emoji go down with the bar, and not back to the letters
        showLetters()
    }

    private func showKeys(_ shows: Bool) {
        hasKeysOpen = shows
        onKeysOpen?()
    }

    // MARK: - Clipboard

    /// In the menu of the strip and in the bar of the emoji panel.
    func openClipboard() {
        guard hasClipboard, offersSearch else { return }
        closeMenu()
        mode = .clipboard
    }

    /// Types a copied text exactly as it is. It wasn't typed by hand, so its words aren't learned.
    func typeClip(_ id: UUID) {
        guard !isReadingMessage, let text = clips.text(of: id) else { return }
        clearRestyle()
        resetTypedRun()
        change(inserting: text, as: .whole(UUID()))
        lastSpaceTap = nil
        updateCanProofread()
        showLetters()
    }

    func editClip(_ id: UUID) {
        guard mode == .clipboard, let text = clips.text(of: id) else { return }
        if isBare { showKeys(true) }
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

    // MARK: - Setup gate

    private static var appGroupDirectory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID)
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Without a key, the simulator gets made-up answers.
    private static var hasKey: Bool { true }
    private static var client: OpenAIClient { TryOut.isOn ? TryOut.client : OpenAIClient(secrets: KeychainStore.shared()) }
    private static func liveLine(names: [String]) -> any LiveLine { TryOut.isOn ? TryOut.Line() : OpenAILiveLine(secrets: KeychainStore.shared(), names: names) }
    #else
    private static var hasKey: Bool { (try? KeychainStore.shared().read()) != nil }
    private static var client: OpenAIClient { OpenAIClient(secrets: KeychainStore.shared()) }
    private static func liveLine(names: [String]) -> any LiveLine { OpenAILiveLine(secrets: KeychainStore.shared(), names: names) }
    #endif

    /// Disables the mic with a message when something needed for dictation is missing.
    private func evaluateSetup() {
        guard let host else { return }
        let message: String?
        if !host.hasFullAccess {
            message = Strings.Message.fullAccessOff
        } else if !Self.hasKey {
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

    func tapMic() {
        switch mic {
        case .idle, .error:
            if !tapByItself() { startRecording(raw: style == .raw) }
        case .recording: finishRecording()
        case .needsSetup, .processing: break
        }
    }

    /// Long press starts a raw (no cleanup) recording; while recording it stops like a tap.
    func longPressMic() {
        switch mic {
        case .idle, .error:
            startRecording(raw: true)
        case .recording: if MicTap.holdFinishes(at: .now, startedAt: startedAt) { stopAndProcess() }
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
        live?.close()
        live = nil
        let recording = recorder.generation
        pendingStop = Task {
            await starting?.value
            // It took so long that the next dictation went ahead: the recorder is that one's now.
            guard recorder.generation == recording else { return nil }
            return try? await recorder.stop()
        }
    }

    private func startRecording(raw: Bool) {
        guard !isStarting, recordingID == nil, let history else { return }
        mode = .letters // the keys stay while it listens
        lendRecorder()
        startedAt = .now
        chipTask?.cancel()
        if case .error = mic { mic = .idle } // an earlier message doesn't stay over the new dictation
        closeMenu()
        clearRestyle()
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
                _ = await Deadline.wait(for: stop, timeout: Self.pendingStopTimeout)
            }
            guard token == startToken else { return discard(record) }
            pendingStop = nil
            // Set only after any earlier stop finished (or was abandoned), so its final chunk can't land in this record.
            recorder.onChunk = { data in try? history.appendAudio(data, to: id) }
            recorder.onLevel = { level in self.levelChanged(level) }
            recorder.onFailure = { self.recorderStoppedByItself() }
            let live = newLive(raw: raw, in: startSession)
            if let live {
                self.live = live
                recorder.onSound = { live.add($0) }
                recorder.onGap = { live.missed() }
            }
            do {
                try await recorder.start(withSound: live != nil)
            } catch {
                guard token == startToken else { return discard(record) }
                detachRecorder()
                self.live = nil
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
            live?.open()
            recordingID = id
            recordingStartedAt = Date()
            levels = Array(repeating: 0, count: Self.levelCount)
            meter = VoiceMeter()
            mic = .recording(seconds: 0, level: 0, raw: raw)
            startTimer()
            // The keyboard or the recorder went away while it was starting: stop right away.
            if !isActive(startSession) || recorderFailed { stopAndProcess() }
        }
    }

    /// For Raw, when it is typed while it is said. Nil when only the recording is sent, at the end.
    func newLive(raw: Bool, in startSession: Int) -> LiveTyping? {
        let settings = AppSettings.load(from: UserDefaults.appGroup ?? .standard)
        guard settings.typesLive(raw: raw) else { return nil }
        return LiveTyping(line: Self.liveLine(names: settings.names), field: dictationDocument,
                          box: { [weak self] in self?.liveBox(startSession) },
                          onTyped: { [weak self] in self?.typedLive($0, of: $1) })
    }

    /// Where a word that was just heard may go. Not while the star steps the cursor through the text: the next word brings it.
    func liveBox(_ startSession: Int) -> (any UITextDocumentProxy)? {
        isActive(startSession) && !isReadingMessage ? proxy : nil
    }

    private func detachRecorder() {
        recorder.onChunk = nil
        recorder.onSound = nil
        recorder.onGap = nil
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
        showLevel(level)
    }

    private func showLevel(_ level: Float) {
        levels.removeFirst()
        levels.append(meter.strength(of: level))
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
        // Read once: the style that writes this dictation is the one the row will highlight.
        let settings = AppSettings.load(from: UserDefaults.appGroup ?? .standard)

        let stopTask = Task { try? await recorder.stop() }
        pendingStop = stopTask
        processingTask = Task {
            // A stop that never ends must not hold back what was already recorded.
            let stopped = await Deadline.wait(for: stopTask, timeout: Self.stopTimeout)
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
                live?.close()
                live = nil
                showChip(cutShort ? Strings.Message.microphoneStopped : Strings.Message.nothingHeard, for: cutShort ? 3 : 2)
                return
            }
            if var record = history.all().first(where: { $0.id == id }) {
                record.duration = duration
                record.status = .pending
                if settings.style == .raw { record.rawMode = true } // chosen while it was said
                try? history.update(record)
            }
            let live = live
            let heard = await live?.finish()
            guard token == dictationToken else { return }
            let pipeline = makePipeline(history, settings: settings)
            // Words that are in the box already can't be an order
            var outcome = await pipeline.process(id, heard: heard, takesOrders: live?.typed.isEmpty ?? true)
            await lastSentence?.value // it was said before this
            if case .order(let said) = outcome {
                guard token == dictationToken, !Task.isCancelled else { return }
                let end = await carryOut(said, settings, in: documentID, stopSession) { token == self.dictationToken }
                guard token == dictationToken, !Task.isCancelled else { return }
                guard end == .noOrder else {
                    Self.claimed.remove(id)
                    processingTask = nil
                    currentRecordID = nil
                    self.live = nil
                    return ended(end, id, settings, isOpen: isActive(stopSession))
                }
                outcome = await pipeline.process(id)
            }
            Self.claimed.remove(id)

            // Cancelled meanwhile: the record is already deleted and the strip is idle; insert nothing.
            guard token == dictationToken, !Task.isCancelled else { return }
            if case .insert = outcome { backspacePressEnded() } // still held, it would delete the message
            var settled: String?
            if case .insert(let text) = outcome, let live, !live.typed.isEmpty, isActive(stopSession), proxy?.fieldID == documentID {
                settled = await settle(live, as: text) // ✕ still takes all of it back
                guard token == dictationToken else { return }
            }
            processingTask = nil
            currentRecordID = nil
            self.live = nil
            let isOpen = isActive(stopSession)
            @MainActor func say(_ text: String, for seconds: Double) {
                if isOpen { return showChip(text, for: seconds) }
                mic = .idle
                Self.sayOnceOpen(text, for: seconds)
            }
            switch outcome {
            case .insert(let text):
                guard isOpen, let proxy, proxy.fieldID == documentID else {
                    // Closed, or the user moved to another field while this was processing: never type there.
                    return say(Strings.Message.savedToHistory, for: 2)
                }
                let inserted: String
                if let live, !live.typed.isEmpty {
                    guard let settled else { return showChip(Strings.Message.savedToHistory, for: 2) }
                    inserted = settled
                } else {
                    inserted = TypingRules.textToInsert(dictated: text, before: proxy.documentContextBeforeInput)
                    change(inserting: inserted, as: .whole(UUID()))
                }
                resetTypedRun() // dictated text isn't hand-typed
                dictated = fieldTakesWords ? text : nil
                offerRestyle(of: id, inserted: inserted, settings)
                let isUntranslated = settings.writesIn != nil && history.all().first { $0.id == id }?.status == .rawOnly
                forget(id, settings)
                mic = .idle
                if cutShort { showChip(Strings.Message.microphoneStoppedEarly, for: 4) }
                else if isUntranslated { showChip(Strings.Message.cannotTranslate, for: 3) }
                updateAutoCapitalization()
            case .nothing:
                if let record = history.all().first(where: { $0.id == id }), record.status != .empty {
                    return say(Strings.Message.savedToHistory, for: 2) // the app has it: it was opened meanwhile
                }
                forget(id, settings)
                say(Strings.Message.nothingHeard, for: 2)
            case .failed(let error):
                say(error.chipText, for: 3)
            case .order: break // not asked for the second time
            }
        }
    }

    /// The row for the dictation that was just put in.
    private func offerRestyle(of id: UUID, inserted: String, _ settings: AppSettings) {
        guard let record = history?.all().first(where: { $0.id == id }), let raw = record.raw, !raw.isEmpty else { return }
        let said = LanguageCommand.parse(raw)
        let script = settings.script(asked: said.script), isTyped = record.rawMode && record.status == .done && script?.isAlways != true
        offerRestyle(inserted: inserted, raw: isTyped ? record.cleaned ?? said.asSaid : said.asSaid, script: script,
                     heard: said.needsSpelling && !isTyped && script?.isAlways != true ? said : nil,
                     as: record.rawMode || record.status == .rawOnly ? .raw : settings.style)
    }

    /// With History off, nothing of a dictation stays once it is typed. What failed, or couldn't be typed, does: it would be lost.
    func forget(_ id: UUID, _ settings: AppSettings) {
        if !settings.keepsHistory { try? history?.delete(id: id) }
    }

    /// Makes what was typed live into `text`, if it isn't already: the last words, or all of it after a broken line. What it
    /// put there, or nil, with nothing changed, when something else was typed meanwhile.
    func settle(_ live: LiveTyping, as text: String) async -> String? {
        let typed = live.typed, whole = typed.prefix(while: \.isWhitespace) + text
        guard whole != typed else { return typed }
        let token = dictationToken
        guard await isBeforeCursor(typed), token == dictationToken else { return nil }
        live.typed = String(whole) // before the app has caught up, so that ✕ knows what to take back
        guard await replace(typed, with: String(whole), at: fieldPlace, as: .whole(live.id)) != nil else {
            live.typed = typed
            return nil
        }
        return String(whole)
    }

    /// `text` just went in at the cursor, while it is said.
    func typedLive(_ text: String, of dictation: UUID) {
        resetTypedRun() // dictated text isn't hand-typed
        guard let proxy else { return }
        let before = (proxy.documentContextBeforeInput ?? "").unicodeScalars.dropLast(text.unicodeScalars.count)
        remember(inserted: text, after: String(String.UnicodeScalarView(before)), as: .whole(dictation))
    }

    private func isBeforeCursor(_ text: String) async -> Bool {
        guard let proxy else { return false }
        await ProxyCursor(proxy: proxy).settle()
        return TypingRules.restyleReplacement(before: proxy.documentContextBeforeInput, inserted: text,
                                              selected: proxy.selectedText) != nil
    }

    // MARK: - Orders

    /// What came of "Mic drop, …".
    private enum OrderEnd: Equatable {
        /// This is in the box now.
        case written(String)
        case done
        /// Nothing changed, and why.
        case refused(String)
        /// It couldn't be asked. Its words stay in History, as those of a dictation.
        case failed(String)
        /// The keyboard was closed meanwhile, or the user went to another box.
        case left
        /// Only a sentence that begins so: it is typed.
        case noOrder
    }

    /// Does what was asked with the text in the box the order was said in. ✕ stops it, as long as nothing was changed.
    private func carryOut(_ said: String, _ settings: AppSettings, in field: UUID?, _ startSession: Int, isWanted: @MainActor () -> Bool) async -> OrderEnd {
        func isStill() -> Bool { isWanted() && isActive(startSession) && proxy?.fieldID == field }
        guard isStill() else { return .left }
        guard !hasSelection else { return .refused(Strings.Message.deselectFirst) }
        backspacePressEnded() // still held, it would delete what is being changed
        switch SpokenOrder.known(in: said) {
        case .undo: return await step(isBack: true)
        case .redo: return await step(isBack: false)
        case .nothing: return .refused(Strings.Message.orderEmpty)
        case nil: break
        }
        // An address or a code is nothing to rewrite, and is never sent
        guard fieldHoldsWriting else { return .refused(Strings.Message.orderNotHere) }
        let start = fieldPlace, (message, moved) = await readMovingCursor(), place = fieldPlace, original = TypedRun(message)
        /// Reading left the cursor at the end. Whatever doesn't take the place of the text finds it where it was.
        func returnCursor() async {
            if isActive(startSession), fieldPlace == place { await moveCursor(by: -moved, to: start) }
        }
        guard isStill() else {
            await returnCursor()
            return .left
        }
        do throws(DictationError) {
            let result = try await Self.client.carryOut(said, on: original.core, writesIn: settings.writesIn, names: settings.names)
            if !isStill() || result.place != .replace || result.text == original.core { await returnCursor() }
            guard isStill() else { return .left }
            switch result.place {
            case .undo: return await step(isBack: true)
            case .redo: return await step(isBack: false)
            case .noText: return .refused(Strings.Message.nothingToChange)
            case .cannot: return .refused(Strings.Message.orderCannot)
            case .dictation: return .noOrder
            case .replace: break
            }
            guard result.text != original.core else { return .refused(Strings.Message.looksGood) }
            resetTypedRun() // what they typed is learned as they typed it
            guard await replace(message, with: original.replacement(fixed: result.text), at: place, as: .whole(UUID())) != nil else {
                return .refused(Strings.Message.changedCannotReplace)
            }
            settlesBy = Self.settles(after: message)
            updateCanProofread()
            return .written(result.text)
        } catch {
            await returnCursor()
            return .failed(Self.proofreadErrorText(error))
        }
    }

    /// The same as Undo and Redo behind the three dots.
    private func step(isBack: Bool) async -> OrderEnd {
        guard (isBack ? undoable : redoable) != nil else { return .refused(isBack ? Strings.Message.nothingToUndo : Strings.Message.nothingToRedo) }
        await walk(isBack: isBack, isOrder: true)?.value
        return .done
    }

    /// History keeps what an order wrote, and the words of one that couldn't be carried out: they may have been no order at all.
    private func ended(_ end: OrderEnd, _ id: UUID, _ settings: AppSettings, isOpen: Bool, isAside: Bool = false) {
        var message: String?
        switch end {
        case .written(let text):
            if settings.keepsHistory, var record = history?.all().first(where: { $0.id == id }) {
                record.cleaned = text
                record.status = .done
                try? history?.update(record)
                try? history?.deleteAudio(for: id)
            } else {
                try? history?.delete(id: id)
            }
        case .done, .noOrder: try? history?.delete(id: id)
        case .refused(let why), .failed(let why): message = why
        case .left: message = Strings.Message.savedToHistory
        }
        if isAside, isDictating { return } // the mic is busy with the next one, which somebody asked for
        guard isOpen else {
            mic = .idle
            if let message { Self.sayOnceOpen(message, for: 3) }
            return
        }
        if let message { showChip(message, for: 3) } else { mic = .idle }
        updateAutoCapitalization()
    }

    // MARK: - Cancel

    var canCancel: Bool {
        isStarting || ownListening == .talking || sentences > 0 || isDictating
    }

    /// Somebody tapped the mic to say something, or that is being written.
    private var isDictating: Bool {
        switch mic {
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
        if ownListening != .off || sentences > 0 { dropSentences() }
        guard isDictating else { return }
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
        if let live { takeBack(live) }
        live = nil
    }

    /// Nothing of a cancelled dictation stays, unless something else was typed after it.
    private func takeBack(_ live: LiveTyping) {
        live.close()
        guard !live.typed.isEmpty else { return }
        Task {
            while isReadingMessage { try? await Task.sleep(for: .milliseconds(10)) } // its end is still being put right
            guard proxy?.fieldID == live.field, await isBeforeCursor(live.typed) else { return }
            _ = await replace(live.typed, with: "", at: fieldPlace, as: .whole(live.id))
        }
    }

    // MARK: - Listening by itself

    /// A tap this soon after it began by itself was meant to begin it.
    private static let tapTooSoon: Duration = .seconds(1)

    /// From when the keyboard is there until it goes.
    private func watchTheBox() {
        stopWatching()
        guard listensByItself || whistlePressesReturn, let history else { return }
        if byItself == nil { byItself = makeByItself(history) }
        ownBox = proxy?.fieldID
        beginAnew()
        watch = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                self?.look()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func stopWatching() {
        watch?.cancel()
        watch = nil
        byItself?.wish(.init())
    }

    private func beginAnew() {
        rest = nil
        isAsked = false
        touchedAt = .now
    }

    private func makeByItself(_ history: HistoryStore) -> ByItself {
        let new = newByItself(recorder, history)
        new.begins = { [weak self] in (self?.proxy?.fieldID, self?.style == .raw) }
        new.longest = Double(AppSettings.load(from: UserDefaults.appGroup ?? .standard).maxRecordingSeconds)
        new.onChange = { [weak self] in self?.ownListeningChanged() }
        new.onLevel = { [weak self] in if self?.ownListening != .off { self?.showLevel($0) } }
        new.onSaid = { [weak self] in self?.write($0) }
        new.onWhistle = { [weak self] in self?.whistled() }
        new.onEnd = { [weak self] never, cut in
            self?.rest = .ended
            if never || cut { self?.showChip(never ? Strings.Message.microphoneUnavailable : Strings.Message.microphoneStoppedEarly, for: 3) }
        }
        new.mic.waits = { [weak self] in
            if let stop = self?.pendingStop { _ = await Deadline.wait(for: stop, timeout: Self.pendingStopTimeout) }
        }
        return new
    }

    /// How the microphone should be now. Looked at twice a second, and at once when something happened. Only what is now counts, not how
    /// it came to that: so nothing that was missed, or came in another order, can leave it on or keep it off.
    private func look() {
        guard let byItself, watch != nil else { return }
        byItself.mic.check()
        if let box = proxy?.fieldID, box != ownBox { // nil for a moment while it changes
            ownBox = box
            byItself.handOn() // said for the box before
            beginAnew()
        }
        let isEmpty = proxy?.hasText == false
        // The app emptied it, so it was sent: the next message can be said again
        if isEmpty, !wasEmpty, rest == .typed || rest == .quiet, .now - deletedAt > .seconds(1) { beginAnew() }
        wasEmpty = isEmpty
        var wish = ByItself.Wish()
        if canListenByItself {
            if ownListening == .quiet, sentences == 0, .now - quietSince > patience { rest = .quiet }
            wish.words = listensByItself && !isDropped && rest == nil
            if wish.words { touchedAt = .now }
            wish.whistle = whistlePressesReturn && !isDropped && rest != .ended && .now - touchedAt < whistlePatience
        }
        if wish.isOn, !byItself.wish.isOn, !isAsked, othersPlay() { return }
        if wish.words, !byItself.wish.words { ownStart = .now }
        byItself.wish(wish)
    }

    /// The box is one to write in, and nothing else is going on: no dictation, no menu, no row, no message that is being changed.
    private var canListenByItself: Bool {
        guard isVisible, host?.isKeyboardInWindow == true, let proxy, !Self.isSecret(proxy), !isStarting, recordingID == nil, processingTask == nil,
              restyle == nil, !isFixing, !isMenuOpen, draft == nil, mode == .letters || mode == .emoji else { return false }
        return switch mic {
        case .idle, .error: true
        case .needsSetup, .recording, .processing: false
        }
    }

    /// Passwords, codes and the numbers of cards.
    private static func isSecret(_ traits: any UITextDocumentProxy) -> Bool {
        let secrets: [UITextContentType] = [.oneTimeCode, .creditCardNumber, .creditCardSecurityCode, .creditCardExpiration]
        return isPassword(traits) || (traits.textContentType ?? nil).map(secrets.contains) == true
    }

    private func ownListeningChanged() {
        guard let byItself else { return }
        let new = byItself.state
        if new != ownListening {
            if ownListening == .off { (levels, meter) = (Array(repeating: 0, count: Self.levelCount), VoiceMeter()) }
            quietSince = .now
            if new != .off { isTappedOff = false }
            ownListening = new
        }
        let waits = byItself.isOpen && new == .off
        if waits != hearsWhistles { hearsWhistles = waits }
    }

    /// The mic drops it and calls it back, when it is turned on. False where it can't listen by itself: there the mic is as always, and it
    /// stays dropped. Held, too.
    private func tapByItself() -> Bool {
        guard listensByItself, let byItself, watch != nil, let proxy, !Self.isSecret(proxy) else { return false }
        if byItself.wish.words {
            if .now - ownStart > Self.tapTooSoon { (isDropped, isTappedOff) = (true, true) }
        } else {
            mode = .letters
            closeMenu()
            clearRestyle()
            guard canListenByItself else { return false }
            chipTask?.cancel()
            if case .error = mic { mic = .idle }
            isDropped = false
            beginAnew()
            isAsked = true
        }
        look()
        return true
    }

    /// Who types doesn't talk. Return and Delete aren't typing.
    private func touchedByHand(isWriting: Bool, isDeleting: Bool) {
        guard byItself != nil else { return }
        touchedAt = .now
        if isDeleting { deletedAt = .now }
        if isWriting, rest == nil { rest = .typed }
        look()
    }

    /// A dictation begins that somebody asked for: the recorder is for that one now.
    private func lendRecorder() {
        guard let byItself else { return }
        byItself.wish(.init())
        let earlier = pendingStop
        pendingStop = Task {
            _ = await earlier?.value
            await byItself.mic.released()
            return nil
        }
    }

    /// Written while it goes on listening, and typed in the order they were said.
    private func write(_ said: ByItself.Said) {
        guard let history else { return }
        let id = said.record.id, settings = AppSettings.load(from: UserDefaults.appGroup ?? .standard)
        guard said.seconds >= Self.minRecordingDuration else { return discard(said.record) }
        Self.claimed.insert(id)
        sentences += 1
        let token = ownToken, startSession = session, before = lastSentence
        let answer = Task { await send(said, settings, history) }
        written[id] = answer
        lastSentence = Task {
            await before?.value
            let outcome = await answer.value
            Self.claimed.remove(id)
            guard token == ownToken else { return }
            let isThere = if case .order(let words) = outcome {
                await carryOut(words, said, settings, history, startSession, token)
            } else {
                await put(outcome, said, settings, startSession, token)
            }
            guard token == ownToken else { return }
            if !isThere { lost += 1 }
            written[id] = nil
            sentences -= 1
            quietSince = .now
        }
    }

    /// "Mic drop, …". False when nothing came of it: then a whistle after it sends nothing.
    private func carryOut(_ words: String, _ said: ByItself.Said, _ settings: AppSettings, _ history: HistoryStore, _ startSession: Int, _ token: UUID) async -> Bool {
        let id = said.record.id
        while isReadingMessage { try? await Task.sleep(for: .milliseconds(10)) } // the cursor is elsewhere for a moment
        guard token == ownToken else { return false }
        let end = await carryOut(words, settings, in: said.box, startSession) { token == self.ownToken }
        guard token == ownToken else { return false }
        if end == .noOrder {
            let outcome = await makePipeline(history, settings: settings).process(id)
            guard token == ownToken else { return false }
            return await put(outcome, said, settings, startSession, token)
        }
        ended(end, id, settings, isOpen: isActive(startSession), isAside: true)
        return switch end {
        case .written, .done: true
        case .refused, .failed, .left, .noOrder: false
        }
    }

    private func send(_ said: ByItself.Said, _ settings: AppSettings, _ history: HistoryStore) async -> PipelineOutcome {
        var record = said.record
        let file = history.audioURL(for: record.id)
        let small = await Task.detached(priority: .userInitiated) { SaidSound.small(file) }.value
        if let small, (try? history.replaceAudio(with: small.sound, for: record.id)) != nil { record.mimeType = small.mimeType }
        record.duration = said.seconds
        record.status = .pending
        if settings.style == .raw { record.rawMode = true } // chosen while it was said
        try? history.update(record)
        return await makePipeline(history, settings: settings).process(record.id, takesOrders: true)
    }

    /// False when the words didn't get into their box.
    private func put(_ outcome: PipelineOutcome, _ said: ByItself.Said, _ settings: AppSettings, _ startSession: Int, _ token: UUID) async -> Bool {
        let id = said.record.id
        func say(_ text: String, for seconds: Double) {
            guard isActive(startSession) else { return Self.sayOnceOpen(text, for: seconds) }
            if !isDictating { showChip(text, for: seconds) }
        }
        while isReadingMessage { try? await Task.sleep(for: .milliseconds(10)) } // the cursor is elsewhere for a moment
        guard token == ownToken else { return false }
        switch outcome {
        case .insert(let text):
            guard isActive(startSession), let proxy, proxy.fieldID == said.box else {
                say(Strings.Message.savedToHistory, for: 2)
                return false
            }
            backspacePressEnded() // still held, it would delete the message
            clearRestyle()
            let inserted = TypingRules.textToInsert(dictated: text, before: proxy.documentContextBeforeInput)
            change(inserting: inserted, as: .whole(UUID()))
            resetTypedRun() // dictated text isn't hand-typed
            dictated = fieldTakesWords ? text : nil
            // Not while it listens: the row takes the place of all else
            if ownListening == .off, sentences == 1 { offerRestyle(of: id, inserted: inserted, settings) }
            let isUntranslated = settings.writesIn != nil && history?.all().first { $0.id == id }?.status == .rawOnly
            forget(id, settings)
            if isUntranslated { say(Strings.Message.cannotTranslate, for: 3) }
            updateAutoCapitalization()
            return true
        case .nothing, .order:
            forget(id, settings) // a cough: nothing to talk about
            return true
        case .failed(let error):
            rest = .ended // the next one would fail as well
            say(error.chipText, for: 3)
            return false
        }
    }

    /// Return, after the words that were said before it. When one of them didn't get there, or the user is elsewhere by then, nothing
    /// is pressed: what is sent can't be taken back.
    private func whistled() {
        guard canListenByItself, let box = proxy?.fieldID else { return }
        touchedAt = .now
        byItself?.handOn()
        let waits = sentences > 0, before = lastSentence, lostBefore = lost, token = ownToken, startSession = session
        lastSentence = Task {
            await before?.value
            if waits { try? await Task.sleep(for: .milliseconds(250)) } // the app still puts the words in
            guard token == ownToken, lost == lostBefore, isActive(startSession), proxy?.fieldID == box, canListenByItself else { return }
            keyFeedback(click: true)
            let before = proxy?.documentContextBeforeInput ?? ""
            returnKey()
            try? await Task.sleep(for: lineShows)
            if token == ownToken, isActive(startSession), proxy?.fieldID == box { takeBackLine(after: before) }
        }
    }

    /// A whistle is there to send. Where the app only makes a new line of Return, the line goes again. Not when something else was
    /// typed meanwhile.
    private func takeBackLine(after before: String) {
        guard let proxy, proxy.hasText else { return } // sent
        let now = proxy.documentContextBeforeInput ?? "" // some apps show only the line, or nothing after a return
        guard now == before + "\n" || now == "\n" || now.isEmpty, proxy.documentContextAfterInput?.isEmpty ?? true else { return }
        change(deleting: 1)
        noteTyped("", deleting: 1)
        updateAutoCapitalization()
        showChip(Strings.Message.cannotSend, for: 3)
    }

    /// ✕: neither what is being said is written, nor what is on its way. While it listens, the mic is dropped as well.
    private func dropSentences() {
        ownToken = UUID()
        if byItself?.wish.words == true { isDropped = true }
        byItself?.drop()
        for (id, answer) in written {
            answer.cancel()
            try? history?.delete(id: id)
            Self.claimed.remove(id)
        }
        written = [:]
        lastSentence = nil
        sentences = 0
        look()
    }

    // MARK: - After a dictation, or for typed text: Raw, Balanced, Polish

    /// Remembers the dictation just inserted, and shows the row.
    func offerRestyle(inserted: String, raw: String, script: OutputScript? = nil, heard: LanguageCommand.Parsed? = nil, as way: Way) {
        restyleToken = UUID()
        restyle = RestyleState(raw: raw, written: inserted.trimmingCharacters(in: .whitespacesAndNewlines), script: script, heard: heard,
                               first: way, inserted: inserted, way: way, documentID: proxy?.fieldID)
        scheduleRestyleExpiry()
    }

    // MARK: - Fix

    /// There is something to fix, and nothing else is going on.
    var canFix: Bool { restyle == nil && !isFixing && canProofread && mic == .idle }

    /// Fix: corrects the mistakes in the whole message and leaves its sentences as they are. It is behind the three dots, as Undo.
    func fixTypos() {
        guard canFix, !isReadingMessage else { return }
        keyFeedback()
        closeMenu()
        guard !hasSelection else { return showChip(Strings.Message.deselectFirst, for: 2) }
        clearRestyle()
        isFixing = true
        let token = restyleToken, startSession = session
        restyleTask = Task {
            let message = await readMessage(), place = fieldPlace
            guard token == restyleToken, isActive(startSession) else { return }
            guard MessageToFix.isWorthFixing(message) else { return endFix(Strings.Message.nothingToFix) }
            // Only hand-typed words are learned, so the run is kept only if it is the whole message.
            let original = TypedRun(message), isHandTyped = typedRun.text == message
            do throws(DictationError) {
                let fixed = try await Self.client.proofread(original.core).trimmingCharacters(in: .whitespacesAndNewlines)
                guard token == restyleToken, isActive(startSession) else { return }
                guard fixed != original.core else { return endFix(Strings.Message.looksGood) }
                guard ProofreadPrompt.isPlausible(original: original.core, fixed: fixed) else { return endFix(Strings.Message.cannotFix) }
                let new = original.replacement(fixed: fixed)
                let newPlace = await replace(message, with: new, at: place, as: .whole(UUID()))
                guard token == restyleToken else { return }
                guard newPlace != nil else { return endFix(Strings.Message.changedCannotFix) }
                settlesBy = Self.settles(after: message)
                setTypedRun(isHandTyped ? new : "")
                endFix()
            } catch {
                guard token == restyleToken, isActive(startSession) else { return }
                endFix(Self.proofreadErrorText(error), for: 3)
            }
        }
    }

    /// `text`: a line in the strip for a moment, when the message is as it was.
    private func endFix(_ text: String? = nil, for seconds: Double = 2) {
        restyleTask = nil
        isFixing = false
        updateCanProofread()
        updateSuggestions()
        if let text { showChip(text, for: seconds) }
    }

    /// The star opens the row for what is in the box. Nothing is changed, read or asked for that.
    func openStyles() {
        guard restyle == nil, !isFixing, canProofread, !isReadingMessage, mic == .idle else { return }
        keyFeedback()
        closeMenu()
        restyleToken = UUID()
        rowTouchedAt = .now
        settlesBy = max(settlesBy, Self.settles(after: ""))
        restyle = RestyleState(raw: "", written: "", inserted: "", typedAt: fieldPlace, documentID: proxy?.fieldID)
    }

    /// Unless something was written for it, or the user opened it: then it stays until it is closed, or something else is typed.
    private func scheduleRestyleExpiry() {
        restyleExpiry?.cancel()
        guard let restyle, restyle.versions.isEmpty, !restyle.isTyped else { return }
        restyleExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(Design.Time.restyleOffer)) } catch { return }
            self?.clearRestyle()
        }
    }

    /// Hides the row and drops what the star or Fix is still writing. The dictation is settled now: learn its words.
    private func clearRestyle() {
        if let dictated {
            self.dictated = nil
            Task { await WordSuggester.shared.learn(dictated, isComplete: true, isDictated: true) }
        }
        restyleToken = UUID()
        if !isReadingMessage { restyleTask?.cancel() } // the cursor would be left in the middle: it stops right after, by the token
        restyleTask = nil
        restyleExpiry?.cancel()
        restyleExpiry = nil
        rowSteps = [:]
        if isFixing { isFixing = false }
        if restyle != nil { restyle = nil }
    }

    /// The cross: the row goes, the text stays as it is. What the star is writing is dropped.
    func closeStyles() {
        guard restyle != nil else { return }
        keyFeedback(click: true)
        clearRestyle()
        updateSuggestions()
    }

    /// The second tap of a double tap, on the star or on an option, would already write something.
    func tapOption(_ way: Way) {
        guard .now - rowTouchedAt > .seconds(Design.Time.doubleTapMic) || restyle?.way != way && restyle?.way != nil else { return }
        rowTouchedAt = .now
        choose(way)
    }

    /// Raw is the words as they were said or typed, in the language everything is always written in. Balanced and Polish write their
    /// first version, or show the last one they wrote. Chosen once more, Polish writes the next one, and the others stay as they are. What is chosen is also how the next dictation is written.
    func choose(_ way: Way) {
        guard let state = restyle, !state.isWorking, mic == .idle, !isReadingMessage else { return }
        if state.way == way {
            guard way == .polish, canProofread else { return }
            keyFeedback()
            return rewrite(way)
        }
        keyFeedback()
        // Always in one language, or heard in other letters: Raw has to be written as well, unless the dictation was
        let writesRaw = way == .raw && state.first != .raw && (state.script?.isAlways == true || state.heard != nil)
        let known = state.versions[way]?.last ?? (way == state.first ? state.message?.start : way == .raw && !writesRaw ? state.message?.raw : nil)
        let old: String, new: String, place: FieldPlace
        if let message = state.message {
            guard let known else { return rewrite(way) }
            (old, new, place) = (message.text, known, message.place)
        } else {
            guard !writesRaw, way == .raw || way == state.first else { return rewrite(way) }
            if state.isTyped { // nothing was written yet: it is as it was typed
                restyle?.way = way
                return setStyle(way)
            }
            guard restyleDeleteCount() != nil else { return lostRestyle() }
            (old, place) = (state.inserted, fieldPlace) // the rest of the message isn't read for this
            new = TypingRules.restyleReplacementText(way == state.first ? state.written : state.raw, inserted: old,
                                                     before: proxy?.documentContextBeforeInput)
        }
        setStyle(way)
        restyle?.isWorking = true
        restyle?.way = way
        let token = restyleToken
        let step = UUID()
        rowSteps[step] = (state, nil)
        restyleTask = Task {
            let newPlace = await replace(old, with: new, at: place, as: .whole(step))
            guard token == restyleToken else { return }
            guard let newPlace else { return lostRestyle() }
            settlesBy = Self.settles(after: old)
            if var message = state.message {
                message.text = new
                message.place = newPlace
                restyle?.message = message
                setTypedRun(message.isHandTyped ? new : "")
            } else {
                restyle?.inserted = new
                if dictated != nil { dictated = way == state.first ? state.written : state.raw }
            }
            finishRestyle()
        }
    }

    /// Balanced or Polish: the first version from the message as it was, the next one of Polish from the one before. Or Raw, when what
    /// was said has to be translated: only the dictation, not what else is in the message.
    private func rewrite(_ way: Way) {
        guard var state = restyle else { return }
        guard !hasSelection else { return showChip(Strings.Message.deselectFirst, for: 2) }
        let rewrite: Rewrite = way == .polish ? .polish : .balanced
        restyle?.isWorking = true
        restyle?.way = way
        restyleExpiry?.cancel()
        let token = UUID()
        restyleToken = token
        let startSession = session
        let before = proxy?.documentContextBeforeInput ?? "", after = proxy?.documentContextAfterInput ?? ""
        restyleTask = Task {
            var message: RewrittenMessage
            if let known = state.message {
                message = known
            } else {
                let text = await readMessage()
                guard token == restyleToken, isActive(startSession) else { return }
                if state.isTyped { restyle?.typedAt = fieldPlace } // the cursor is at the end now
                let said = RewrittenMessage.Said(message: text, inserted: state.inserted, before: before, after: after)
                message = RewrittenMessage(
                    text: text, said: said, raw: said.written(as: state.raw), start: said.written(as: state.written),
                    isHandTyped: typedRun.text == text, place: fieldPlace)
                // What the dictation was written as is the first version of that option
                if let first = state.first, first != .raw { state.versions[first] = [message.start] }
                state.message = message
                restyle?.message = message
                restyle?.versions = state.versions
            }
            // Balanced keeps everything that was said, and Polish may have left some of it out
            let last = state.versions[way]?.last ?? (way == .polish ? message.start : message.raw), original = TypedRun(way == .raw ? state.raw : last)
            // What was taken back while it was said isn't written: "at 10:30, no wait, 11:15"
            let isSpoken = way == .raw || state.versions[way] == nil && (state.first == .raw || state.first == .polish && way == .balanced)
            guard MessageToFix.isWorthFixing(last) else { return pauseRestyle(Strings.Message.nothingToPolish, way: state.way) }
            do throws(DictationError) {
                let names = AppSettings.load(from: UserDefaults.appGroup ?? .standard).names
                var isFinal = true
                let answer = if way == .raw, let heard = state.heard {
                    await {
                        let spelled = await Self.client.spelled(heard, names: names)
                        isFinal = spelled != nil // by rules for now, and asked for again the next time
                        return spelled ?? heard.asSaid
                    }()
                } else if way == .raw {
                    RawText.write(try await Self.client.cleanup(transcript: original.core, systemPrompt: SpokenNames.told(CleanupPrompt.raw(script: state.script ?? .romanized), names)))
                } else {
                    try await Self.client.rewrite(original.core, as: rewrite, isSpoken: isSpoken, script: state.script, names: names)
                }
                guard token == restyleToken, isActive(startSession) else { return }
                var end: String?
                switch rewrite.verdict(original: original.core, answer: answer, isSpoken: isSpoken, script: state.script) {
                case .good: break
                case .noFurther:
                    end = Strings.Message.looksGood
                    if state.versions[way] != nil { return pauseRestyle(end ?? "", way: state.way) }
                case .refused: return pauseRestyle(Strings.Message.cannotRewrite, way: state.way)
                }
                // Already as good as it gets: that is the first version
                var new = end == nil ? original.replacement(fixed: answer) : last
                if way == .raw, end == nil {
                    let words = new
                    new = message.said.written(as: words)
                    // Nowhere, or in two places
                    guard new != message.said.message || words == state.inserted.trimmingCharacters(in: .whitespaces) else {
                        return pauseRestyle(Strings.Message.cannotRewrite, way: state.way)
                    }
                }
                if new != message.text {
                    let step = UUID()
                    rowSteps[step] = (state, nil)
                    let newPlace = await replace(message.text, with: new, at: message.place, as: .whole(step))
                    guard token == restyleToken else { return }
                    guard let newPlace else { return lostRestyle() }
                    settlesBy = Self.settles(after: message.text)
                    message.text = new
                    message.place = newPlace
                }
                if isFinal { restyle?.versions[way, default: []].append(new) }
                restyle?.message = message
                setTypedRun(message.isHandTyped ? new : "")
                setStyle(way)
                finishRestyle()
                if let end, way != .raw { showChip(end, for: 2) }
            } catch {
                guard token == restyleToken, isActive(startSession) else { return }
                pauseRestyle(Self.proofreadErrorText(error), way: state.way, for: 3)
            }
        }
    }

    private func finishRestyle() {
        restyleTask = nil
        restyle?.isWorking = false
        updateCanProofread()
        scheduleRestyleExpiry()
    }

    /// A line in place of the row for a moment; the text is as it was, and so is what was chosen.
    private func pauseRestyle(_ text: String, way: Way?, for seconds: Double = 2) {
        restyle?.way = way
        finishRestyle()
        showChip(text, for: seconds)
    }

    /// The text isn't what the keyboard left there: it stays as the user has it.
    private func lostRestyle() {
        clearRestyle()
        showChip(Strings.Message.changedCannotReplace, for: 2)
    }

    /// True while what the row is about is still in its field, right before the cursor.
    private func stillThere(_ state: RestyleState) -> Bool {
        guard let proxy, proxy.fieldID == state.documentID else { return false }
        if state.isWorking { return true } // checked before anything is replaced
        guard let message = state.message else {
            guard let place = state.typedAt else { return restyleDeleteCount() != nil }
            guard place != fieldPlace else { return true }
            guard let now = caughtUp(place) else { return false }
            restyle?.typedAt = now
            return true
        }
        guard message.place != fieldPlace else { return true }
        guard let now = caughtUp(message.place) else { return false }
        restyle?.message?.place = now
        return true
    }

    /// How many characters to delete to replace the inserted dictation, or nil when the field no longer matches.
    private func restyleDeleteCount() -> Int? {
        guard let proxy, let state = restyle, proxy.fieldID == state.documentID else { return nil }
        return TypingRules.restyleReplacement(before: proxy.documentContextBeforeInput, inserted: state.inserted,
                                              selected: proxy.selectedText)
    }

    // MARK: - Word suggestions

    /// The strip shows suggestions: something is typed, and no message or row needs the space.
    var showsSuggestions: Bool {
        guard isTyping, !isBare, mode == .letters, !isStarting, restyle == nil else { return false }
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
        clearRestyle()
        let addsSpace = after?.first?.isWhitespace != true
        let text = addsSpace ? word + " " : word
        isReplacing = true
        change(deleting: TypingRules.deleteBackwardCount(for: context.partial), inserting: text)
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
    private static let swipeWords = Bundle(for: KeyboardModel.self).url(forResource: "swipe-words", withExtension: "bin")
        .flatMap(SwipeWords.init(contentsOf:))

    /// A finger that starts on a letter now may swipe.
    var canSwipe: Bool {
        swipeTyping && page == 0 && mode == .letters && fieldHoldsWriting && !isReadingMessage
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
        clearRestyle()
        isReplacing = true
        change(deleting: TypingRules.deleteBackwardCount(for: old), inserting: new.inserted, as: new.inserted.isEmpty ? .deleting : .typing)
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

    // MARK: - The message

    /// Mirrors a keyboard edit into `typedRun`, and refreshes whether the star is on.
    private func noteTyped(_ inserted: String, deleting: Int = 0) {
        touchedByHand(isWriting: !inserted.isEmpty && inserted != "\n", isDeleting: deleting > 0)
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

    /// Fix and the star are on whenever the field has words in it. Runs on every keystroke, so the field is only read
    /// when nothing was typed by hand, and the value is only assigned when it changes.
    private func updateCanProofread() {
        let can = fieldHoldsWriting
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

    /// The whole message, with the cursor left at its end; or, where the app doesn't allow that, what is shown.
    private func readMessage() async -> String { await readMovingCursor().message }

    /// `moved`: how far the cursor is from where it was.
    private func readMovingCursor() async -> (message: String, moved: Int) {
        guard let proxy else { return ("", 0) }
        isReplacing = true
        isReadingMessage = true
        let cursor = CountingCursor(ProxyCursor(proxy: proxy))
        let message = await MessageToFix.read(cursor)
        isReplacing = false
        isReadingMessage = false
        // The cursor may have moved off the typed run.
        if !typedRun.text.isEmpty, !typedRunStillMatches() { resetTypedRun(stillTyping: true) }
        return (message ?? MessageToFix.visiblePart(proxy.documentContextBeforeInput ?? ""), cursor.moved)
    }

    /// Puts the cursor back to `place`, which is `offset` away.
    private func moveCursor(by offset: Int, to place: FieldPlace) async {
        guard offset != 0, let proxy, !hasSelection else { return }
        isReplacing = true
        isReadingMessage = true
        let cursor = ProxyCursor(proxy: proxy)
        _ = await cursor.move(by: offset)
        // An app's own box counts 🙂 as two and a web page as one, so there it can be a few letters too far
        var steps = 0
        while fieldPlace != place, steps < 12, await cursor.move(by: 1) { steps += 1 }
        if fieldPlace != place, steps > 0 { _ = await cursor.move(by: -steps) }
        isReplacing = false
        isReadingMessage = false
    }

    /// When a slow app has caught up with a new text for this one: later with more to replace.
    private static func settles(after old: String) -> Date { Date().addingTimeInterval(0.5 + Double(old.count) / 500) }

    /// The new place, if a slow app is only catching up with what the keyboard put at `place`. Nil if it is another text.
    private func caughtUp(_ place: FieldPlace) -> FieldPlace? {
        let now = fieldPlace
        guard Date() < settlesBy, now.documentID == place.documentID, !now.before.isEmpty,
              place.before.hasSuffix(now.before) || now.before.hasSuffix(place.before) else { return nil }
        return now
    }

    private func setTypedRun(_ text: String) {
        typedRun = TypedRun(text)
        typedRunDocument = text.isEmpty ? nil : proxy?.fieldID
        endsWithAutoSpace = false
    }

    /// Changes `old`, which ended at the cursor when it was at `place`, into `new`. Nil, with nothing changed, if the
    /// cursor or the text isn't as it was; otherwise the new place. `kind`: nil when it is a step that is undone or done again.
    private func replace(_ old: String, with new: String, at place: FieldPlace, as kind: EditHistory.Kind?) async -> FieldPlace? {
        guard let proxy, fieldPlace == place, !hasSelection else { return nil }
        let edit = MessageToFix.edit(from: old, to: new)
        isReplacing = true
        isReadingMessage = true
        change(deleting: edit.deleteCount, inserting: edit.insert, as: kind, of: old)
        let cursor = ProxyCursor(proxy: proxy)
        await cursor.settle(steadyFor: 8)
        // Safari can go on saying that the box is empty, as it was for a moment. It looks again when the cursor moves.
        let now = proxy.documentContextBeforeInput ?? ""
        if !new.isEmpty, now.isEmpty || !(new.hasSuffix(now) || now.hasSuffix(new)) {
            for offset in [-1, 1] { _ = await cursor.move(by: offset) }
        }
        isReplacing = false
        isReadingMessage = false
        lastSpaceTap = nil
        fieldHoldsWriting = Self.holdsWriting(proxy)
        updateAutoCapitalization()
        return fieldPlace
    }

    /// Everything the keyboard types or deletes in the app goes through here, so that it can be undone. `kind`: nil when it is
    /// itself an undo. `known`: the text whose end is deleted, when the app may show less of it.
    private func change(deleting count: Int = 0, inserting text: String = "", as kind: EditHistory.Kind? = .typing, of known: String? = nil) {
        guard let proxy else { return }
        if let kind {
            closeMenu()
            remember(deleting: count, of: known, inserting: text, as: kind)
        }
        for _ in 0..<count { proxy.deleteBackward() }
        if !text.isEmpty { proxy.insertText(text) }
    }

    /// Before it is done.
    private func remember(deleting count: Int, of known: String?, inserting text: String, as kind: EditHistory.Kind) {
        guard let proxy else { return }
        let before = proxy.documentContextBeforeInput ?? "", selected = proxy.selectedText ?? ""
        // The first delete takes what is selected
        let count = selected.isEmpty ? count : count - 1
        let shown = known.map { before.hasSuffix($0) ? before : $0 } ?? before
        let removed = TypingRules.deleted(by: count, from: shown)
        let isHidden = shown.isEmpty ? proxy.hasText && proxy.documentContextAfterInput?.isEmpty ?? true
            : TypingRules.deleteBackwardCount(for: removed) < count
        if count > 0, isHidden {
            edits = EditHistory() // the app doesn't show what goes, so nothing up to here can be put back
            return
        }
        let lead = String(String.UnicodeScalarView(shown.unicodeScalars.dropLast(removed.unicodeScalars.count)))
        remember(removed: removed + selected, inserted: text, after: lead, as: kind)
    }

    private func remember(removed: String = "", inserted: String, after lead: String, as kind: EditHistory.Kind) {
        guard let proxy, let field = proxy.fieldID else { return }
        if field != editsField || !hasClipboard { edits = EditHistory() }
        editsField = field
        guard hasClipboard else { return } // a password
        edits.add(removed: removed, inserted: inserted, after: lead, before: proxy.documentContextAfterInput ?? "", as: kind)
    }

    // MARK: - The three dots

    /// The strip has room for them. Not in password boxes.
    var offersMenu: Bool {
        hasClipboard && mode != .clipboard && draft == nil && canWalk && !isStarting
    }

    /// Undo needs no mic. Before that is set up, its message has the strip unless something is typed.
    private var canWalk: Bool { if case .needsSetup = mic { showsSuggestions } else { mic == .idle } }

    func openMenu() {
        guard offersMenu, !isMenuOpen, !isWriting else { return }
        keyFeedback(click: true)
        showsMenu = true
        isMenuOpen = true
        updateMenu()
    }

    /// iOS lets a keyboard open its app only with Full Access.
    var canOpenSettings: Bool { host?.hasFullAccess == true }

    /// The star or Fix is changing the message.
    var isWriting: Bool { isFixing || restyle?.isWorking == true }

    func closeMenu() { if isMenuOpen { isMenuOpen = false } }

    private var undoable: EditHistory.Step? { step(\.inserted) { $0.undoable(before: $1, after: $2) } }
    private var redoable: EditHistory.Step? { step(\.removed) { $0.redoable(before: $1, after: $2) } }

    /// `text`: what has to be in the box for it.
    private func step(_ text: KeyPath<EditHistory.Step, String>, _ find: (EditHistory, String, String) -> EditHistory.Step?) -> EditHistory.Step? {
        guard let proxy, let field = proxy.fieldID, field == editsField, !hasSelection else { return nil }
        let step = find(edits, proxy.documentContextBeforeInput ?? "", proxy.documentContextAfterInput ?? "")
        // Some apps show nothing after a return. In an empty box, that return has sent it
        return proxy.hasText || step?[keyPath: text].isEmpty == true ? step : nil
    }

    private func updateMenu() {
        guard isMenuOpen, !isReplacing else { return }
        let (undo, redo) = (undoable != nil, redoable != nil)
        if canUndo != undo { canUndo = undo }
        if canRedo != redo { canRedo = redo }
    }

    /// The last word that was typed, all that was deleted, a dictation, a copied text or a rewrite: back to how it was before.
    @discardableResult func undo() -> Task<Void, Never>? { walk(isBack: true) }
    @discardableResult func redo() -> Task<Void, Never>? { walk(isBack: false) }

    /// One step after the other, so that quick taps are all done. `isOrder`: it was said, so the mic is still busy with that.
    private func walk(isBack: Bool, isOrder: Bool = false) -> Task<Void, Never>? {
        keyFeedback()
        let earlier = undoTask, startSession = session
        undoTask = Task {
            await earlier?.value
            guard isActive(startSession), canWalk || isOrder, !isReadingMessage, !isWriting,
                  let step = isBack ? undoable : redoable else { return updateMenu() }
            let (old, new) = isBack ? (step.inserted, step.removed) : (step.removed, step.inserted)
            guard let place = await replace(old, with: new, at: fieldPlace, as: nil) else { return updateMenu() }
            if isBack { edits.undo() } else { edits.redo() }
            settlesBy = Self.settles(after: old)
            swiped = nil
            endsWithAutoSpace = false
            if !typedRun.text.hasSuffix(old) {
                setTypedRun("")
            } else if step.kind == .typing || new.isEmpty {
                typedRun.deleteBackward(old.count)
                if !new.isEmpty { typedRun.insert(new) }
            } else {
                resetTypedRun(stillTyping: true) // what came back may be a dictation or a copied text: nothing to learn from
            }
            if let row = restyle { walkRow(row, step.kind, isBack: isBack, at: place) }
            updateCanProofread()
            updateSuggestions()
            updateMenu()
        }
        return undoTask
    }

    /// The row as it was at that step, or none when the step is older than the row.
    private func walkRow(_ row: RestyleState, _ kind: EditHistory.Kind, isBack: Bool, at place: FieldPlace) {
        guard case .whole(let number) = kind, let states = rowSteps[number], var state = isBack ? states.before : states.after else {
            if !row.isTyped { dictated = nil } // it was the dictation: nothing to learn from
            return clearRestyle()
        }
        if isBack { rowSteps[number]?.after = row }
        state.message?.place = place
        if state.isTyped { state.typedAt = place }
        restyle = state
        if state.message == nil, dictated != nil { dictated = state.way == .raw ? state.raw : state.written }
        if let way = state.way { setStyle(way) }
        scheduleRestyleExpiry()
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

    /// Knows how far it has moved the cursor.
    @MainActor private final class CountingCursor: FieldCursor {
        private let cursor: ProxyCursor
        private(set) var moved = 0

        init(_ cursor: ProxyCursor) { self.cursor = cursor }

        var before: String? { cursor.before }
        var after: String? { cursor.after }

        func move(by offset: Int) async -> Bool {
            let hasMoved = await cursor.move(by: offset)
            if hasMoved { moved += offset }
            return hasMoved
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

    private func makePipeline(_ history: HistoryStore,
                              settings: AppSettings = AppSettings.load(from: UserDefaults.appGroup ?? .standard)) -> DictationPipeline {
        DictationPipeline(client: Self.client,
                          history: history,
                          settings: settings)
    }

    private func isActive(_ startedIn: Int) -> Bool {
        isVisible && session == startedIn && host?.isKeyboardInWindow == true
    }

    private static func sayOnceOpen(_ text: String, for seconds: Double) {
        untold = (text, seconds)
        open?.sayWhatIsUntold()
    }

    /// Not over a dictation or another message: then the next time.
    private func sayWhatIsUntold() {
        guard let untold = Self.untold, mic == .idle, !isStarting else { return }
        Self.untold = nil
        showChip(untold.text, for: untold.seconds)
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

extension UITextDocumentProxy {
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
        (isWithoutKeys, hasKeysOpen) = (scene.hasPrefix("bare-"), scene.hasSuffix("-opened"))
        let scene = scene.replacingOccurrences(of: "bare-", with: "").replacingOccurrences(of: "-opened", with: "")
        chipTask?.cancel()
        mic = .idle
        (ownListening, hearsWhistles, sentences) = (.off, false, 0)
        isStarting = false
        style = .default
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
        case "fix-offered":
            canProofread = true
            showsMenu = true
            isMenuOpen = true
        case "fix-undo":
            canProofread = true
            showsMenu = true
            isMenuOpen = true
            canUndo = true
        case "restyle":
            canProofread = true
            restyle = RestyleState(raw: "", written: "", inserted: "", way: .polish, versions: [.polish: ["", ""]], documentID: nil)
        case "error": mic = .error(content.error)
        case "voice-starting":
            isStarting = true
        case "voice-listening", "voice-listening-dark":
            levels = Array(repeating: 0.75, count: Self.levelCount)
            mic = .recording(seconds: content.voiceSeconds, level: 0.08, raw: false)
        case "voice-writing":
            mic = .processing
        case "listening-waits": ownListening = .quiet
        case "listening-writes": (ownListening, sentences) = (.quiet, 1)
        case "whistle-waits": hearsWhistles = true
        case "voice-done":
            canProofread = true
            restyle = RestyleState(raw: "", written: "", first: .balanced, inserted: "", way: .balanced, documentID: nil)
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
