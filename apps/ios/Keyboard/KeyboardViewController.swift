import UIKit
import SwiftUI
import DictationCore

/// Hosts the mic strip (SwiftUI) above the key grid (UIKit) and forwards lifecycle events to `KeyboardModel`.
final class KeyboardViewController: UIInputViewController, KeyboardHost {
    private var root: UIView?
    private var model: KeyboardModel?
    private var grid: KeyboardGridView?
    private var strip: UIView?
    private var voice: UIView?
    /// The emoji panel or emoji search, whichever is open.
    private var emoji: UIView?

    /// The keyboard's root view is a `UIInputView` that adopts `UIInputViewAudioFeedback`, which is what
    /// lets `UIDevice.playInputClick()` sound (with Full Access and the user's Keyboard Clicks setting).
    override func loadView() {
        let root = KeyboardInputView(frame: .zero, inputViewStyle: .keyboard)
        root.allowsSelfSizing = true // height comes from the 260 pt @999 constraint below
        self.root = root
        inputView = root
        view = root // same object; set explicitly so loadView always leaves a view
    }

    /// iOS can keep a closed keyboard's root view for as long as the process lives. Emptied, it is only a bare
    /// view; otherwise the keys, the model and the recorder's web view would stay with it, over 1 MB per opening.
    isolated deinit {
        guard let root else { return }
        DispatchQueue.main.async { root.subviews.forEach { $0.removeFromSuperview() } }
    }

    /// Once per process.
    private static let turnOffWebCache: Void = WebCache.turnOff()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = KeyboardTheme.background
        Self.turnOffWebCache

        let recorder = WebAudioRecorder(hostView: view)
        let model = KeyboardModel(recorder: recorder, history: HistoryStore.shared())
        model.host = self
        self.model = model

        // The strip observes only mic/level/cleanup state, never per-keystroke key state.
        let strip = UIHostingController(rootView: MicStripView(model: model))
        strip.view.backgroundColor = .clear
        strip.safeAreaRegions = []
        strip.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(strip)
        // Below the recorder's hidden 1×1 web view (which ignores touches), as in the spike proven on device.
        view.insertSubview(strip.view, at: 0)
        strip.didMove(toParent: self)

        let grid = KeyboardGridView(model: model)
        grid.translatesAutoresizingMaskIntoConstraints = false
        // Above the strip, so a top-row key's popup can rise over it.
        view.insertSubview(grid, aboveSubview: strip.view)
        self.grid = grid

        // The voice screen covers the strip and keys; hidden (and its animation paused) until a dictation starts.
        let voice = UIHostingController(rootView: VoiceScreenView(model: model))
        voice.view.backgroundColor = .clear
        voice.safeAreaRegions = []
        voice.view.translatesAutoresizingMaskIntoConstraints = false
        // Its SwiftUI content must never drive the keyboard's height (the 260 pt constraint decides it).
        voice.sizingOptions = []
        voice.view.setContentHuggingPriority(.defaultLow, for: .vertical)
        voice.view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        voice.view.isHidden = true
        voice.view.alpha = 0
        addChild(voice)
        view.insertSubview(voice.view, aboveSubview: grid)
        voice.didMove(toParent: self)
        self.voice = voice.view
        self.strip = strip.view

        model.onKeyStateChange = { [weak self] in self?.keyStateChanged() }
        model.onVoiceModeChange = { [weak self] on in self?.voiceModeChanged(on) }
        model.onEmojiModeChange = { [weak self] mode in self?.emojiModeChanged(mode) }

        let height = view.heightAnchor.constraint(equalToConstant: KeyboardTheme.totalHeight)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            height,
            strip.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            strip.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            strip.view.topAnchor.constraint(equalTo: view.topAnchor),
            strip.view.heightAnchor.constraint(equalToConstant: KeyboardTheme.stripHeight),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grid.topAnchor.constraint(equalTo: strip.view.bottomAnchor),
            grid.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            voice.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            voice.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            voice.view.topAnchor.constraint(equalTo: view.topAnchor),
            voice.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model?.willAppear()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        model?.didAppear()
        Task { await WordSuggester.shared.warmUp() }
        // iOS calls this back on a background queue, so the closure must not be the main actor's.
        requestSupplementaryLexicon { @Sendable lexicon in
            Task { @MainActor in
                await WordSuggester.shared.use(lexicon.entries.map {
                    WordSuggester.Shortcut(input: $0.userInput.lowercased(), text: $0.documentText)
                })
            }
        }
        // The system's edge-gesture gate delays touches that begin or end near the screen edges (the bottom
        // row); keys must get them immediately.
        view.window?.gestureRecognizers?.forEach {
            $0.delaysTouchesBegan = false
            $0.delaysTouchesEnded = false
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        grid?.cancelAllTouches()
        model?.willDisappear()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        model?.setShowsGlobe(needsInputModeSwitchKey)
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        model?.textDidChange()
    }

    /// Keys ↔ voice screen. The keys melt into the mic, then the voice screen rises; back, the keys spring out.
    private func voiceModeChanged(_ on: Bool) {
        guard let grid, let strip, let voice else { return }
        let animated = view.window != nil
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        // The strip's mic, in the grid's coordinates: where the keys melt to and spring from.
        let mic = CGPoint(x: grid.bounds.width - 30, y: -KeyboardTheme.stripHeight / 2)
        grid.setMelted(on, toward: mic, animated: animated)
        if on {
            voice.isHidden = false
            voice.transform = reduceMotion || !animated ? .identity : CGAffineTransform(scaleX: 0.96, y: 0.96)
            UIView.animate(withDuration: animated ? 0.2 : 0) { strip.alpha = 0 }
            UIView.animate(withDuration: animated ? Design.Time.voiceIn : 0, delay: animated ? 0.14 : 0,
                           usingSpringWithDamping: 0.85, initialSpringVelocity: 0, options: [.beginFromCurrentState]) {
                voice.alpha = 1
                voice.transform = .identity
            }
        } else {
            UIView.animate(withDuration: animated ? Design.Time.voiceOut : 0, delay: 0, options: [.beginFromCurrentState]) {
                voice.alpha = 0
                voice.transform = reduceMotion || !animated ? .identity : CGAffineTransform(scaleX: 0.97, y: 0.97)
                strip.alpha = 1
            } completion: { _ in
                guard self.model?.voiceMode == false else { return }
                voice.isHidden = true
                voice.transform = .identity
            }
        }
        UIAccessibility.post(notification: .screenChanged, argument: on ? voice : grid)
    }

    /// Keys ↔ emoji panel, in the same place, ↔ emoji search, which covers the strip and the number row and keeps
    /// the letters. The panel and search exist only while open (see `EmojiPanelView`).
    private func emojiModeChanged(_ mode: KeyboardModel.EmojiMode) {
        guard let grid, let strip, let model else { return }
        emoji?.removeFromSuperview()
        emoji = nil
        model.onEmojiQueryChange = nil
        grid.cancelAllTouches()
        grid.refresh()
        grid.isHidden = mode == .panel
        strip.isHidden = mode == .search
        var focus: UIView = grid
        switch mode {
        case .off:
            break
        case .panel:
            let panel = EmojiPanelView(model: model)
            show(panel, from: grid.topAnchor, to: grid.bottomAnchor)
            focus = panel
        case .search:
            let search = EmojiSearchView(model: model)
            model.onEmojiQueryChange = { [weak search] in search?.queryChanged() }
            show(search, from: view.topAnchor, to: grid.topAnchor, extending: KeyboardTheme.rowHeight)
            focus = search.initialFocus
        }
        UIAccessibility.post(notification: .screenChanged, argument: focus)
    }

    /// Behind the grid, so the popups of the top letter row rise over the search results. (The panel hides the grid.)
    private func show(_ emojiView: UIView, from top: NSLayoutYAxisAnchor, to bottom: NSLayoutYAxisAnchor,
                      extending extra: CGFloat = 0) {
        guard let grid else { return }
        emojiView.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(emojiView, belowSubview: grid)
        NSLayoutConstraint.activate([
            emojiView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            emojiView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emojiView.topAnchor.constraint(equalTo: top),
            emojiView.bottomAnchor.constraint(equalTo: bottom, constant: extra),
        ])
        emoji = emojiView
        emojiView.alpha = 0
        UIView.animate(withDuration: 0.15, delay: 0, options: .allowUserInteraction) { emojiView.alpha = 1 }
    }

    /// Key state changed: relabel the grid.
    ///
    /// Light or dark is never set here: the keys take it from the window, as the panel iOS draws behind them does.
    /// `keyboardAppearance` can't be used: it keeps its old value when the theme changes with the keyboard open.
    private func keyStateChanged() {
        grid?.refresh()
    }

    // MARK: - KeyboardHost

    var isKeyboardInWindow: Bool { viewIfLoaded?.window != nil }

    func attachInputModeSwitch(to button: UIButton) {
        button.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
    }
}

#if PICTURES
extension KeyboardViewController {
    func stage(_ scene: String, suggestions: [String], error: String, search: String, seconds: Int) {
        model?.stage(scene, suggestions: suggestions, error: error, search: search, seconds: seconds)
    }
}
#endif

/// Root input view: enables the system key click for `playInputClick()`.
final class KeyboardInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}
