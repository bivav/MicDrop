import DictationCore
import UIKit

/// The key area. Draws every key with plain views/layers and owns all touches on it:
///
/// - Multi-touch; each `UITouch` maps to the key under it (the key containing the point, else the nearest
///   key, so gaps and margins never drop a tap).
/// - Characters, space, return and page keys commit on touch-up, on the key the finger is over then
///   (sliding onto another key retargets, like iOS).
/// - Rollover: a new touch landing while another release key is still down commits that earlier key first,
///   so fast two-thumb typing never drops or reorders characters (`TouchRollover`).
/// - Shift and backspace act on press; backspace repeats until its touch ends or is cancelled.
/// - A cancelled touch commits nothing.
///
/// Per keystroke nothing is laid out: pressed state and the popup are layer property changes, and keys are
/// relabelled only when the shift/page/return state actually changed (`refresh`).
final class KeyboardGridView: UIView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }

    /// The model state the keys show; `refresh` only touches keys when this changes.
    private struct Snapshot: Equatable {
        var page: Int
        var shift: ShiftState
        var showsGlobe: Bool
        var returnLabel: String
        var returnIsPrimary: Bool
    }

    private let model: KeyboardModel
    private let globe = UIButton(type: .custom)
    private let popupBubble = CALayer()
    private let popupLabel = CATextLayer()

    private var rows: [[Key]] = []
    private var keys: [Key] = []
    private var keyFrames: [CGRect] = []
    /// Reused across pages; the first `keys.count` are visible.
    private var caps: [KeyCapView] = []
    private var tracker = TouchRollover<ObjectIdentifier, Key>()
    private var shown: Snapshot?
    private var laidOutSize: CGSize = .zero
    private var needsKeyLayout = true

    init(model: KeyboardModel) {
        self.model = model
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        clipsToBounds = false // the popup rises above the top row

        globe.setImage(UIImage(systemName: "globe", withConfiguration: KeyboardTheme.symbolConfiguration), for: .normal)
        globe.tintColor = KeyboardTheme.text
        globe.accessibilityLabel = "Next keyboard"
        model.attachGlobe(globe)
        addSubview(globe)

        popupBubble.cornerRadius = KeyboardTheme.popupCornerRadius
        popupBubble.cornerCurve = .continuous
        popupBubble.shadowOffset = CGSize(width: 0, height: 1)
        popupBubble.shadowRadius = 4
        popupBubble.zPosition = 10
        popupBubble.isHidden = true
        popupLabel.alignmentMode = .center
        popupBubble.addSublayer(popupLabel)
        layer.addSublayer(popupBubble)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.updatePopup() }
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Model state → keys

    /// Re-reads the model's key state and updates only what changed. Called whenever the model reports a change.
    func refresh() {
        let now = Snapshot(page: model.page, shift: model.shift, showsGlobe: model.showsGlobe,
                           returnLabel: model.returnLabel, returnIsPrimary: model.returnIsPrimary)
        guard now != shown else { return }
        let old = shown
        shown = now
        if old?.page != now.page || old?.showsGlobe != now.showsGlobe { rebuildKeys(for: now) }
        for (i, key) in keys.enumerated() { caps[i].configure(key: key, face: face(for: key, in: now)) }
        showPressed()
    }

    private func rebuildKeys(for state: Snapshot) {
        rows = Layouts.rows(page: state.page).map { row in state.showsGlobe ? row : row.filter { $0 != .globe } }
        keys = rows.flatMap { $0 }
        while caps.count < keys.count {
            let cap = KeyCapView()
            cap.onActivate = { [weak self] key in self?.activate(key) }
            insertSubview(cap, belowSubview: globe)
            caps.append(cap)
        }
        for (i, cap) in caps.enumerated() { cap.isHidden = i >= keys.count }
        globe.isHidden = !keys.contains(.globe)
        needsKeyLayout = true
        setNeedsLayout()
    }

    private func face(for key: Key, in s: Snapshot) -> KeyFace {
        switch key {
        case .character(let c):
            let text = s.page == 0 && s.shift != .off ? c.uppercased() : c
            return KeyFace(text: text, isCharacterFont: true, fill: .character, accessibilityLabel: text)
        case .shift:
            return KeyFace(symbol: s.shift == .off ? "shift" : s.shift == .once ? "shift.fill" : "capslock.fill",
                           tint: s.shift == .off ? .text : .accent, underline: s.shift == .locked,
                           isSelected: s.shift != .off, accessibilityLabel: "shift")
        case .backspace:
            return KeyFace(symbol: "delete.left", accessibilityLabel: "delete")
        case .page(_, let label):
            return KeyFace(text: label, accessibilityLabel: label)
        case .globe:
            return KeyFace() // the UIButton on top draws the symbol and is the accessibility element
        case .space:
            return KeyFace(text: "space", tint: .secondary, fill: .character, accessibilityLabel: "space")
        case .returnKey:
            return KeyFace(text: s.returnLabel, tint: s.returnIsPrimary ? .onAccent : .text,
                           fill: s.returnIsPrimary ? .primary : .special, accessibilityLabel: s.returnLabel)
        }
    }

    // MARK: - Layout (only on size or page changes)

    override func layoutSubviews() {
        super.layoutSubviews()
        guard needsKeyLayout || bounds.size != laidOutSize else { return }
        needsKeyLayout = false
        laidOutSize = bounds.size
        keyFrames = Layouts.frames(rows: rows, page: shown?.page ?? 0, in: bounds.size,
                                   hGap: KeyboardTheme.horizontalGap, vGap: KeyboardTheme.verticalGap)
        for (i, frame) in keyFrames.enumerated() {
            caps[i].frame = frame
            // The globe button covers the whole cell (gaps included) so the system menu gets those touches.
            if keys[i] == .globe {
                globe.frame = frame.insetBy(dx: -KeyboardTheme.horizontalGap / 2, dy: -KeyboardTheme.verticalGap / 2)
            }
        }
        popupLabel.contentsScale = traitCollection.displayScale
        updatePopup()
    }

    private func key(at point: CGPoint) -> Key? {
        if needsKeyLayout { layoutIfNeeded() }
        return KeyHitResolver.index(at: point, in: keyFrames).map { keys[$0] }
    }

    // MARK: - Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            // Rollover first, so the earlier key lands before this one acts (and a page switch it makes
            // applies before this touch is resolved).
            for key in tracker.flush() { commit(key) }
            guard let key = key(at: touch.location(in: self)), key != .globe else { continue }
            model.keyFeedback(click: true)
            if key.isHeld {
                tracker.begin(ObjectIdentifier(touch), on: key, mode: .hold)
                if key == .backspace { model.backspacePressBegan() } else { model.tapShift() }
            } else {
                tracker.begin(ObjectIdentifier(touch), on: key, mode: .commitOnRelease)
            }
        }
        showPressed()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        var changed = false
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard tracker.isPending(id), let key = key(at: touch.location(in: self)),
                  !key.isHeld, key != .globe else { continue }
            if tracker.move(id, to: key) { changed = true }
        }
        if changed { showPressed() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            release(tracker.end(ObjectIdentifier(touch)))
        }
        showPressed()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { release(tracker.cancel(ObjectIdentifier(touch))) }
        showPressed()
    }

    /// Drops every tracked touch without committing (e.g. the keyboard is going away).
    func cancelAllTouches() {
        for key in tracker.cancelAll() where key == .backspace { model.backspacePressEnded() }
        showPressed()
    }

    private func release(_ release: TouchRollover<ObjectIdentifier, Key>.Release) {
        switch release {
        case .commit(let key): commit(key)
        case .endHold(let key): if key == .backspace { model.backspacePressEnded() }
        case .none: break
        }
    }

    private func commit(_ key: Key) {
        switch key {
        case .character(let c): model.type(c)
        case .space: model.space()
        case .returnKey: model.returnKey()
        case .page(let page, _): model.showPage(page)
        case .shift, .backspace, .globe: break
        }
    }

    /// VoiceOver double-tap on a key.
    private func activate(_ key: Key) {
        model.keyFeedback(click: true)
        switch key {
        case .backspace: model.backspace()
        case .shift: model.tapShift()
        default: commit(key)
        }
    }

    // MARK: - Pressed state and popup (layer changes only)

    private func showPressed() {
        let pressed = tracker.pressedKeys
        for i in keys.indices { caps[i].setPressed(pressed.contains(keys[i])) }
        updatePopup()
    }

    private func updatePopup() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let key = tracker.pendingKey, case .character = key, let i = keys.firstIndex(of: key),
              i < keyFrames.count, let text = caps[i].face.text else {
            popupBubble.isHidden = true
            return
        }
        let traits = traitCollection
        let frame = keyFrames[i]
        let height = KeyboardTheme.popupHeight
        let width = max(frame.width + 12, 40)
        let x = min(max(frame.midX - width / 2, 1), bounds.width - width - 1)
        popupBubble.frame = CGRect(x: x, y: frame.minY - height - 2, width: width, height: height)
        popupBubble.backgroundColor = KeyboardTheme.popup.resolvedColor(with: traits).cgColor
        popupBubble.shadowColor = UIColor.black.cgColor
        popupBubble.shadowOpacity = traits.userInterfaceStyle == .dark ? 0.35 : 0.14
        popupBubble.shadowPath = UIBezierPath(roundedRect: popupBubble.bounds,
                                              cornerRadius: KeyboardTheme.popupCornerRadius).cgPath
        let font = KeyboardTheme.popupFont
        popupLabel.string = NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: KeyboardTheme.text.resolvedColor(with: traits),
        ])
        popupLabel.frame = CGRect(x: 0, y: (height - font.lineHeight) / 2, width: width, height: font.lineHeight)
        popupBubble.isHidden = false
    }
}
