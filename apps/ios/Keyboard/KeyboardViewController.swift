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
    /// As much as the voice notes above it need.
    private var stripTop: NSLayoutConstraint?
    private var notes: UIView?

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
        model.onNotesChange = { [weak self] in self?.showNotes() }

        let height = view.heightAnchor.constraint(equalToConstant: KeyboardTheme.totalHeight)
        height.priority = UILayoutPriority(999)
        self.height = height
        let stripHeight = strip.view.heightAnchor.constraint(equalToConstant: KeyboardTheme.stripHeight)
        self.stripHeight = stripHeight
        let stripTop = strip.view.topAnchor.constraint(equalTo: view.topAnchor)
        self.stripTop = stripTop
        NSLayoutConstraint.activate([
            height,
            strip.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            strip.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stripTop,
            stripHeight,
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grid.topAnchor.constraint(equalTo: strip.view.bottomAnchor),
            grid.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            wave.widthAnchor.constraint(equalToConstant: SilkWaveView.size.width),
            wave.heightAnchor.constraint(equalToConstant: SilkWaveView.size.height),
            wave.leadingAnchor.constraint(equalTo: view.trailingAnchor, constant: MicButton.waveAt - MicButton.wide - KeyboardTheme.sideMargin),
            wave.centerYAnchor.constraint(equalTo: strip.view.topAnchor, constant: KeyboardTheme.stripTop + Design.Size.stripMic / 2),
            stage.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stage.topAnchor.constraint(equalTo: strip.view.topAnchor),
            stage.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            seat.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            seat.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            seat.topAnchor.constraint(equalTo: stage.topAnchor),
            seat.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hasDictationKey = true // or iOS shows its own mic below the keys: a second one, that isn't MicDrop's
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
        if let notes, notes.bounds.width != view.bounds.width { showNotes() } // other lines
        placeMenu()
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
        setStripHeight(model.draft != nil ? KeyboardTheme.editorHeight : mode == .emojiSearch ? KeyboardTheme.stripHeight + KeyboardTheme.rowHeight : KeyboardTheme.stripHeight)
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
        move(from: old, wasBeside: wasBeside, isBeside: isBeside)
        if let edited { (panel as? ClipPanelView)?.take(edited.field, for: edited.id, at: edited.place.offsetBy(dx: 0, dy: -rise)) }
        if edited != nil, !UIAccessibility.isReduceMotionEnabled { // the bar comes back from up there
            strip.transform = CGAffineTransform(translationX: 0, y: -rise)
            UIView.animate(springDuration: 0.46, bounce: 0.16, options: .allowUserInteraction) { strip.transform = .identity } // not in shared/design: a test on the iPhone first
        }
        UIAccessibility.post(notification: .screenChanged, argument: focus)
    }

    /// Over the bar and the keys. It exists only while it is open.
    private func showMenu() {
        guard menu == nil, let model else { return } // opened again while it closed
        let width = { [weak self] in self?.view.bounds.width ?? 0 }
        let menu = OverlayView(BarMenu(model: model) { [weak self] in
            self?.menu?.removeFromSuperview()
            self?.menu = nil
            if self?.panel == nil { UIAccessibility.post(notification: .screenChanged, argument: self?.strip) } // a panel says it itself
        }, isOpen: { [weak model] in model?.isMenuOpen == true }, isInside: { BarMenu.open(in: width()).contains($0) },
           close: { [weak model] in model?.closeMenu() })
        menu.cover(view)
        self.menu = menu
        placeMenu()
        UIAccessibility.post(notification: .screenChanged, argument: menu)
    }

    /// How much taller the keyboard is while a copied text is edited. What is new is above.
    private var rise: CGFloat { KeyboardTheme.editorHeight - KeyboardTheme.stripHeight }

    private func setStripHeight(_ new: CGFloat) {
        stripHeight?.constant = new
        showNotes()
    }

    /// Voice notes, above everything else. The keyboard is as much taller as they need.
    private func showNotes() {
        guard let model, let stripHeight, let stripTop else { return }
        if model.showsNotes, notes == nil {
            let card = UIHostingController(rootView: VoiceNoteCard(model: model))
            card.view.backgroundColor = .clear
            card.safeAreaRegions = []
            card.view.autoresizingMask = [] // `viewWillLayoutSubviews` sees another width, and asks for the height again
            addChild(card)
            view.addSubview(card.view)
            card.didMove(toParent: self)
            notes = card.view
        } else if !model.showsNotes, let notes {
            children.first { $0.view === notes }?.removeFromParent()
            notes.removeFromSuperview()
            self.notes = nil
        }
        let room = notes == nil ? 0 : VoiceNoteCard.height(of: model.notes, width: view.bounds.width)
        notes?.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: room)
        stripTop.constant = room
        height?.constant = room + stripHeight.constant + KeyboardTheme.keysHeight
        placeMenu()
    }

    /// Over the bar and the keys, not over the voice notes.
    private func placeMenu() {
        menu?.frame = view.bounds.inset(by: UIEdgeInsets(top: stripTop?.constant ?? 0, left: 0, bottom: 0, right: 0))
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
    }

    /// While a copied text is edited it is taller.
    var stagedHeight: CGFloat { height?.constant ?? KeyboardTheme.totalHeight }
}
#endif

/// Root input view: enables the system key click for `playInputClick()`.
final class KeyboardInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}
