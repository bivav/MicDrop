import UIKit
import SwiftUI
import DictationCore

/// Hosts the mic strip (SwiftUI) above the key grid (UIKit) and forwards lifecycle events to `KeyboardModel`.
final class KeyboardViewController: UIInputViewController, KeyboardHost {
    private var root: UIView?
    private var model: KeyboardModel?
    private var grid: KeyboardGridView?
    private var strip: UIView?
    private var wave: UIView?
    private var seat: UIView?
    /// The emoji panel, emoji search or the clipboard, whichever is open.
    private var panel: UIView?
    /// The one that was open before, on its way out.
    private weak var leaving: UIView?
    /// The emoji or the clipboard are in the place of the keys.
    private var areKeysAway = false
    /// Above the keys while a copied text is edited.
    private var editor: ClipEditorView?
    /// The three dots, while they are open.
    private var menu: OverlayView?
    private var height: NSLayoutConstraint?
    private var stripHeight: NSLayoutConstraint?
    private var stripAtTop: NSLayoutConstraint?
    private var stripAtBottom: NSLayoutConstraint?
    /// Nothing slides, if somebody prefers that. Tests say it themselves.
    var isStill = { UIAccessibility.isReduceMotionEnabled }

    /// The keyboard's root view is a `UIInputView` that adopts `UIInputViewAudioFeedback`, which is what
    /// lets `UIDevice.playInputClick()` sound (with Full Access and the user's Keyboard Clicks setting).
    override func loadView() {
        let root = KeyboardInputView(frame: .zero, inputViewStyle: .keyboard)
        root.allowsSelfSizing = true // height comes from the `height` constraint below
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
        model.readSettings()
        self.model = model

        // The strip observes only mic/level/cleanup state, never per-keystroke key state.
        let stage = MochiStage(model: model)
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

        stage.translatesAutoresizingMaskIntoConstraints = false
        stage.onDrop = { [weak grid, weak stage] drop in
            guard let grid, let stage else { return }
            grid.shake(drop.hits.map { MochiDrop.Hit(time: $0.time, place: grid.convert($0.place, from: stage), power: $0.power) })
        }
        view.insertSubview(stage, aboveSubview: grid)
        let wave = stage.wave
        wave.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(wave, aboveSubview: strip.view)
        self.wave = wave
        let seat = stage.seat
        seat.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(seat, aboveSubview: wave)
        self.seat = seat

        self.strip = strip.view

        model.onKeyStateChange = { [weak self] in self?.keyStateChanged() }
        model.onModeChange = { [weak self] mode in self?.modeChanged(mode) }
        model.onDraftChange = { [weak self] in self?.editor?.draftChanged() }
        model.onMenuOpen = { [weak self] in self?.showMenu() }
        model.onMenuClose = { [weak self] in self?.menuCloses() }
        model.onKeysOpen = { [weak self] in self?.moveKeys() }

        let height = view.heightAnchor.constraint(equalToConstant: KeyboardTheme.totalHeight)
        height.priority = UILayoutPriority(999)
        self.height = height
        let stripHeight = strip.view.heightAnchor.constraint(equalToConstant: KeyboardTheme.stripHeight)
        self.stripHeight = stripHeight
        let stripAtTop = strip.view.topAnchor.constraint(equalTo: view.topAnchor)
        self.stripAtTop = stripAtTop
        stripAtBottom = strip.view.topAnchor.constraint(equalTo: view.bottomAnchor, constant: -KeyboardTheme.bareHeight)
        // As tall as the keys are, also while there is only the bar: they lie below the keyboard then.
        let gridHeight = grid.heightAnchor.constraint(equalToConstant: KeyboardTheme.keysHeight)
        NSLayoutConstraint.activate([
            height,
            strip.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            strip.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stripAtTop,
            stripHeight,
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grid.topAnchor.constraint(equalTo: strip.view.bottomAnchor),
            gridHeight,
            wave.widthAnchor.constraint(equalToConstant: SilkWaveView.size.width),
            wave.heightAnchor.constraint(equalToConstant: SilkWaveView.size.height),
            wave.leadingAnchor.constraint(equalTo: view.trailingAnchor, constant: MicButton.waveAt - MicButton.wide - KeyboardTheme.sideMargin),
            wave.centerYAnchor.constraint(equalTo: strip.view.topAnchor, constant: KeyboardTheme.stripTop + Design.Size.stripMic / 2),
            stage.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stage.topAnchor.constraint(equalTo: view.topAnchor),
            stage.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            seat.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            seat.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            seat.topAnchor.constraint(equalTo: stage.topAnchor),
            seat.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
        ])
        fit()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hasDictationKey = true // or iOS shows its own mic below the keys: a second one, that isn't MicDrop's
        model?.willAppear()
        fit() // the switch may have been turned meanwhile
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        model?.didAppear()
        let names = UserDefaults.appGroup.map(AppSettings.load(from:))?.names ?? []
        Task { await WordSuggester.shared.warmUp(names: names) }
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

    /// Keys ↔ the emoji panel or the clipboard, in the same place, ↔ emoji search, which is in place of the strip.
    /// They exist only while open (see `EmojiPanelView`).
    private func modeChanged(_ mode: KeyboardModel.Mode) {
        guard let grid, let strip, let model else { return }
        let old = panel, wasBeside = areKeysAway, card = model.draft.flatMap { (old as? ClipPanelView)?.give($0.id) }
        let edited = mode == .clipboard ? editor?.handOver() : nil
        panel = nil
        // One row taller for what is above the keys, so that all of them stay.
        if !model.isBare { setStripHeight(model.draft != nil ? KeyboardTheme.editorHeight : mode == .emojiSearch ? KeyboardTheme.stripHeight + KeyboardTheme.rowHeight : KeyboardTheme.stripHeight) }
        showEditor(model.draft != nil, from: card)
        model.onEmojiQueryChange = nil
        grid.cancelAllTouches()
        let isBeside = mode == .emoji || mode == .clipboard
        if !isBeside { grid.refresh() } // on their way out they stay as they are
        strip.isHidden = mode == .emojiSearch || editor != nil
        wave?.isHidden = strip.isHidden
        seat?.isHidden = strip.isHidden
        var focus: UIView = grid
        switch mode {
        case .letters:
            break
        case .clipEdit:
            focus = editor?.initialFocus ?? grid
        case .clipboard:
            let panel = ClipPanelView(model: model)
            show(panel, from: grid.topAnchor, to: grid.bottomAnchor)
            view.sendSubviewToBack(panel) // the cards go on under the bar
            focus = panel
        case .emoji:
            let panel = EmojiPanelView(model: model)
            show(panel, from: grid.topAnchor, to: grid.bottomAnchor)
            focus = panel
        case .emojiSearch:
            let search = EmojiSearchView(model: model)
            model.onEmojiQueryChange = { [weak search] in search?.queryChanged() }
            show(search, from: view.topAnchor, to: grid.topAnchor)
            focus = search.initialFocus
        }
        if model.isBare { moveBare(from: old) } else { move(from: old, wasBeside: wasBeside, isBeside: isBeside) }
        if let edited { (panel as? ClipPanelView)?.take(edited.field, for: edited.id, at: edited.place.offsetBy(dx: 0, dy: -rise)) }
        if edited != nil, !UIAccessibility.isReduceMotionEnabled { // the bar comes back from up there
            strip.transform = CGAffineTransform(translationX: 0, y: -rise)
            UIView.animate(springDuration: 0.46, bounce: 0.16, options: .allowUserInteraction) { strip.transform = .identity } // not in shared/design: a test on the iPhone first
        }
        UIAccessibility.post(notification: .screenChanged, argument: model.isBare && mode == .letters ? strip : focus)
    }

    /// Without keys the keyboard is only its bar. For the clipboard it is as tall as ever, with the bar on top, and for the three dots
    /// as tall as they get, with the bar below, where it was. iOS draws the panel behind it, and never slides that: it takes three pictures
    /// for every new height, so many small steps lag. It changes once, in the same picture as the bar, and only what is in it moves.
    private func fit() {
        guard let model, let grid else { return }
        defer { view.setNeedsLayout() } // or iOS may leave the keyboard as tall as it was: nothing in it has moved yet
        let isBare = model.isBare
        (grid.alpha, grid.isUserInteractionEnabled, grid.accessibilityElementsHidden) = (isBare ? 0 : 1, !isBare, isBare)
        guard isBare else {
            setBarAtBottom(false)
            height?.constant = (stripHeight?.constant ?? KeyboardTheme.stripHeight) + KeyboardTheme.keysHeight // the keys are back
            return
        }
        setBarAtBottom(model.mode == .letters)
        height?.constant = model.mode != .letters ? KeyboardTheme.totalHeight : model.isMenuOpen ? BarMenu.bareHeight : KeyboardTheme.bareHeight
    }

    private func setBarAtBottom(_ isAtBottom: Bool) {
        (isAtBottom ? stripAtTop : stripAtBottom)?.isActive = false
        (isAtBottom ? stripAtBottom : stripAtTop)?.isActive = true
    }

    /// The clipboard of a keyboard without keys comes from below its bar, where the three dots have made room, and the bar moves along.
    /// It goes at once, as the emoji do when everything is put away.
    private func moveBare(from old: UIView?) {
        let isStill = isStill(), down = down, bar = bar
        leaving?.removeFromSuperview()
        leaving = nil
        old?.removeFromSuperview()
        areKeysAway = panel != nil
        grid?.isHidden = panel != nil // the emoji may have just come, and the letters be on their way out
        grid?.transform = .identity
        bar.forEach { $0.layer.removeAllAnimations() } // it may still be on its way up with the clipboard
        fit()
        guard let panel else { return }
        view.layoutIfNeeded()
        view.setNeedsLayout() // for iOS, as in `fit`
        if isStill { panel.alpha = 0 } else { (bar + [panel]).forEach { $0.transform = down } }
        UIView.animate(springDuration: isStill ? 0.15 : 0.42, bounce: 0.04, options: [.allowUserInteraction, .beginFromCurrentState]) { // not in shared/design: how it moves, as in Android's KeyboardView.kt
            panel.alpha = 1
            (bar + [panel]).forEach { $0.transform = .identity }
        }
    }

    /// All the keys of a keyboard without keys are there at once, a little below their place, and rise into it. They go at once, too.
    private func moveKeys() {
        guard let model, let grid else { return }
        guard model.mode == .letters else { // a copied text is edited: they come from the side, with its field
            grid.isHidden = true
            return fit()
        }
        grid.cancelAllTouches()
        grid.layer.removeAllAnimations() // they may still be on their way
        grid.transform = .identity
        fit()
        if !model.isBare {
            grid.isHidden = false
            grid.refresh()
            if !isStill() { grid.transform = CGAffineTransform(translationX: 0, y: KeyboardTheme.rowHeight / 2) }
            UIView.animate(springDuration: 0.3, bounce: 0.04, options: .allowUserInteraction) { grid.transform = .identity } // not in shared/design: iOS can't slide the whole keyboard, as Android does
        }
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    /// The bar, with what lies over it: the wave and Mochi.
    private var bar: [UIView] { [strip, wave, seat].compactMap { $0 } }

    /// From the place of the bar above the keys to where it is without them.
    private var down: CGAffineTransform { CGAffineTransform(translationX: 0, y: KeyboardTheme.totalHeight - KeyboardTheme.bareHeight) }

    /// Over the bar and the keys. It exists only while it is open.
    private func showMenu() {
        guard let model else { return }
        if model.isBare {
            fit()
            view.superview?.layoutIfNeeded()
        }
        guard menu == nil else { return } // opened again while it closed
        let width = { [weak self] in self?.view.bounds.width ?? 0 }
        let menu = OverlayView(BarMenu(model: model) { [weak self] in
            self?.menu?.removeFromSuperview()
            self?.menu = nil
            if self?.model?.isBare == true { self?.fit() }
            if self?.panel == nil { UIAccessibility.post(notification: .screenChanged, argument: self?.strip) } // a panel says it itself
        }, isOpen: { [weak model] in model?.isMenuOpen == true }, isInside: { [weak self, isBare = model.isBare] in (isBare ? BarMenu.bareOpen(in: self?.view.bounds.size ?? .zero) : BarMenu.open(in: width())).contains($0) },
           close: { [weak model] in model?.closeMenu() })
        menu.cover(view)
        self.menu = menu
        UIAccessibility.post(notification: .screenChanged, argument: menu)
    }

    /// Without keys the room above the bar goes as soon as they are small enough to do without it, not once they have closed.
    private func menuCloses() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in // not in shared/design: how it moves, only iOS draws the panel itself
            guard let self, let model, model.isBare, model.mode == .letters, !model.isMenuOpen else { return } // opened again
            fit()
        }
    }

    /// How much taller the keyboard is while a copied text is edited. What is new is above.
    private var rise: CGFloat { KeyboardTheme.editorHeight - KeyboardTheme.stripHeight }

    private func setStripHeight(_ new: CGFloat) {
        stripHeight?.constant = new
        height?.constant = new + KeyboardTheme.keysHeight
    }

    /// `card`: where the text was held. It becomes the field.
    private func showEditor(_ shows: Bool, from card: CGRect?) {
        guard shows != (editor != nil), let grid, let strip, let model else { return }
        editor?.removeFromSuperview()
        editor = nil
        guard shows else { return }
        let editor = ClipEditorView(model: model)
        editor.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(editor, belowSubview: grid)
        NSLayoutConstraint.activate([
            editor.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            editor.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            editor.topAnchor.constraint(equalTo: strip.topAnchor),
            editor.bottomAnchor.constraint(equalTo: strip.bottomAnchor),
        ])
        self.editor = editor
        view.layoutIfNeeded()
        editor.come(from: card, rise: rise)
    }

    /// Behind the grid, so the popups of the top letter row rise over the search results. (The panels hide the grid.)
    private func show(_ panel: UIView, from top: NSLayoutYAxisAnchor, to bottom: NSLayoutYAxisAnchor) {
        guard let grid else { return }
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(panel, belowSubview: grid)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.topAnchor.constraint(equalTo: top),
            panel.bottomAnchor.constraint(equalTo: bottom),
        ])
        self.panel = panel
    }

    /// The emoji and the clipboard lie to the right of the keys, and their place moves over there and back: nothing fades
    /// into something else. A touch already counts for where everything is going.
    private func move(from old: UIView?, wasBeside: Bool, isBeside: Bool) {
        guard let grid else { return }
        view.layoutIfNeeded()
        let new = panel, side = CGAffineTransform(translationX: view.bounds.width, y: 0), otherSide = side.inverted()
        let isStill = UIAccessibility.isReduceMotionEnabled
        leaving?.removeFromSuperview()
        leaving = old
        areKeysAway = isBeside
        old?.isUserInteractionEnabled = false
        guard wasBeside || isBeside, !isStill else { // search comes in the place of the bar
            old?.removeFromSuperview()
            grid.isHidden = isBeside
            grid.transform = .identity
            new?.alpha = 0
            UIView.animate(withDuration: 0.15, delay: 0, options: .allowUserInteraction) { new?.alpha = 1 }
            return
        }
        if grid.isHidden { grid.transform = otherSide }
        grid.isHidden = false
        if isBeside { new?.transform = side } else { new?.alpha = 0 }
        UIView.animate(springDuration: 0.42, bounce: 0.04, options: [.allowUserInteraction, .beginFromCurrentState]) { // not in shared/design: a test on the iPhone first
            new?.transform = .identity
            new?.alpha = 1
            old?.transform = isBeside ? otherSide : side
            grid.transform = isBeside ? otherSide : .identity
        } completion: { [weak self, weak old] _ in
            old?.removeFromSuperview()
            guard let self, areKeysAway, let grid = self.grid else { return }
            grid.isHidden = true
            grid.transform = .identity // the panels are laid out along it
        }
    }

    /// Key state changed: relabel the grid.
    ///
    /// Light or dark is never set here: the keys take it from the window, as the panel iOS draws behind them does.
    /// `keyboardAppearance` can't be used: it keeps its old value when the theme changes with the keyboard open.
    private func keyStateChanged() {
        if model?.mode != .emoji, model?.mode != .clipboard { grid?.refresh() }
    }

    // MARK: - KeyboardHost

    var isKeyboardInWindow: Bool { viewIfLoaded?.window != nil }

    func attachInputModeSwitch(to button: UIButton) {
        button.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
    }
}

#if PICTURES
extension KeyboardViewController {
    func stage(_ scene: String, _ content: KeyboardModel.SceneContent) {
        model?.stage(scene, content)
        fit()
    }

    /// While a copied text is edited it is taller.
    var stagedHeight: CGFloat { height?.constant ?? KeyboardTheme.totalHeight }

    func openMenu() { model?.openMenu() }
    func closeMenu() { model?.closeMenu() }

    var keysAlpha: CGFloat { grid?.alpha ?? 0 }

    /// How much there is above the bar right now.
    var aboveBar: CGFloat { strip?.layer.presentation()?.frame.minY ?? 0 }
}
#endif

/// Root input view: enables the system key click for `playInputClick()`.
final class KeyboardInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}
