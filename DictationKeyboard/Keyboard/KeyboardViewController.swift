import UIKit
import SwiftUI
import DictationCore

/// Hosts the mic strip (SwiftUI) above the key grid (UIKit) and forwards lifecycle events to `KeyboardModel`.
final class KeyboardViewController: UIInputViewController, KeyboardHost {
    private var model: KeyboardModel?
    private var grid: KeyboardGridView?

    /// The keyboard's root view is a `UIInputView` that adopts `UIInputViewAudioFeedback`, which is what
    /// lets `UIDevice.playInputClick()` sound (with Full Access and the user's Keyboard Clicks setting).
    override func loadView() {
        let root = KeyboardInputView(frame: .zero, inputViewStyle: .keyboard)
        root.allowsSelfSizing = true // height comes from the 260 pt @999 constraint below
        inputView = root
        view = root // same object; set explicitly so loadView always leaves a view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = KeyboardTheme.background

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

        model.onKeyStateChange = { [weak self] in self?.keyStateChanged() }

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
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model?.willAppear()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        model?.didAppear()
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

    /// Key state changed: relabel the grid and follow the host field's requested appearance.
    private func keyStateChanged() {
        grid?.refresh()
        let style: UIUserInterfaceStyle = switch model?.appearanceIsDark {
        case true?: .dark
        case false?: .light
        case nil: .unspecified
        }
        if view.overrideUserInterfaceStyle != style { view.overrideUserInterfaceStyle = style }
    }

    // MARK: - KeyboardHost

    var isKeyboardInWindow: Bool { viewIfLoaded?.window != nil }

    func attachInputModeSwitch(to button: UIButton) {
        button.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
    }
}

/// Root input view: enables the system key click for `playInputClick()`.
final class KeyboardInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}
