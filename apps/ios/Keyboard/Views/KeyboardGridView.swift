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
/// - Shift and backspace act on press (after a 30 ms arming delay, see `holdArmingDelay`); backspace repeats
///   until its touch ends or is cancelled, or until any other touch begins (that ends the repeat for good).
///   While shift is held, every letter typed is uppercase.
/// - A cancelled touch commits nothing.
/// - Swipe typing: a finger that starts on a letter and quickly leaves it (`SwipeDetector`) stops being a tap; its
///   path is drawn and goes to the model, which types the word when it lifts.
///
/// Per keystroke nothing is laid out: pressed state and the popup are layer property changes, and keys are
/// relabelled only when the shift/page/return state actually changed (`refresh`).
final class KeyboardGridView: UIView {
    /// A hold key (shift, backspace) acts only once its touch has survived this long without being cancelled,
    /// so a system edge swipe that starts on it (and is cancelled within a few ms) neither deletes nor toggles.
    /// A tap shorter than this, or another touch landing first, arms it immediately — nothing is lost.
    private static let holdArmingDelay: Duration = .seconds(Design.Time.holdArming)

    /// The model state the keys show; `refresh` only touches keys when this changes.
    private struct Snapshot: Equatable {
        var page: Int
        var shift: ShiftState
        var showsGlobe: Bool
        var returnLabel: String
        var returnIsPrimary: Bool
        /// Emoji search: its results stand where the number row was, and return goes back to the emoji panel.
        var isSearching: Bool
    }

    private let model: KeyboardModel
    private let globe = UIButton(type: .custom)
    private let popupBubble = CALayer()
    private let popupLabel = CATextLayer()
    private let trail = CAShapeLayer()

    private var rows: [[Key]] = []
    private var keys: [Key] = []
    private var keyFrames: [CGRect] = []
    /// What each key types, lowercased (nil for non-character keys): the inputs to `KeyTargeting`.
    private var keyCharacters: [Character?] = []
    /// Reused across pages; the first `keys.count` are visible.
    private var caps: [KeyCapView] = []
    private var tracker = TouchRollover<ObjectIdentifier, Key>()
    /// Hold touches that haven't acted yet, with the timer that will arm them.
    private var unarmedHolds: [ObjectIdentifier: (key: Key, timer: Task<Void, Never>)] = [:]
    /// The newest finger, if it started on a letter: a tap until its detector says it is a swipe.
    private var swipe: (id: ObjectIdentifier, detector: SwipeDetector, path: [SIMD2<Float>], times: [TimeInterval])?
    /// When the last letter was typed, on the touches' clock.
    private var lastLetter: TimeInterval?
    private var shown: Snapshot?
    private var laidOutSize: CGSize = .zero
    private var needsKeyLayout = true
    /// Height given up at the top while searching emoji. Touches there go to the results behind this view.
    private var topInset: CGFloat = 0

    init(model: KeyboardModel) {
        self.model = model
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        clipsToBounds = false // the popup rises above the top row

        globe.setImage(UIImage(systemName: "globe", withConfiguration: KeyboardTheme.symbolConfiguration), for: .normal)
        globe.tintColor = KeyboardTheme.text
        globe.accessibilityLabel = Strings.Key.nextKeyboard
        model.attachGlobe(globe)
        addSubview(globe)

        popupBubble.cornerRadius = KeyboardTheme.popupCornerRadius
        popupBubble.cornerCurve = .continuous
        popupBubble.shadowOffset = CGSize(width: 0, height: 1)
        popupBubble.zPosition = 10
        popupBubble.isHidden = true
        popupLabel.alignmentMode = .center
        popupBubble.addSublayer(popupLabel)
        layer.addSublayer(popupBubble)

        trail.fillColor = nil
        trail.lineWidth = Design.Size.trail
        trail.lineCap = .round
        trail.lineJoin = .round
        trail.zPosition = 9
        trail.opacity = 0
        layer.addSublayer(trail)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.updatePopup() }
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Voice screen transition

    /// Bumped on every melt/unmelt so a superseded animation's completion does nothing.
    private var meltGeneration = 0

    /// Melted: the keys shrink toward `point` (this view's coordinates, e.g. the mic) and fade, nearest first,
    /// then the whole grid stays hidden. Unmelted: they spring back out from `point`. Reduce Motion fades.
    func setMelted(_ melted: Bool, toward point: CGPoint, animated: Bool) {
        meltGeneration += 1
        let generation = meltGeneration
        let views: [UIView] = Array(caps.prefix(keys.count)) + (globe.isHidden ? [] : [globe])
        if melted { cancelAllTouches() } // also clears pressed keys and the popup
        isUserInteractionEnabled = false
        let reset = { for v in views { v.transform = .identity; v.alpha = 1 } }

        guard animated, !UIAccessibility.isReduceMotionEnabled, window != nil else {
            reset()
            UIView.animate(withDuration: animated ? 0.2 : 0) { self.alpha = melted ? 0 : 1 }
            isUserInteractionEnabled = !melted
            return
        }

        func distance(_ v: UIView) -> CGFloat { hypot(v.center.x - point.x, v.center.y - point.y) }
        let maxDistance = max(1, views.map(distance).max() ?? 1)
        func shrunk(_ v: UIView) -> CGAffineTransform {
            CGAffineTransform(translationX: (point.x - v.center.x) * 0.6, y: (point.y - v.center.y) * 0.6)
                .scaledBy(x: 0.12, y: 0.12)
        }

        if melted {
            alpha = 1
            for v in views {
                UIView.animate(withDuration: Design.Time.melt, delay: Design.Time.meltSpread * distance(v) / maxDistance,
                               options: [.curveEaseIn, .beginFromCurrentState]) {
                    v.transform = shrunk(v)
                    v.alpha = 0
                }
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(420))
                guard let self, self.meltGeneration == generation else { return }
                self.alpha = 0
                reset()
            }
        } else {
            for v in views { v.transform = shrunk(v); v.alpha = 0 }
            alpha = 1
            for v in views {
                UIView.animate(withDuration: Design.Time.unmelt, delay: Design.Time.unmeltSpread * distance(v) / maxDistance,
                               usingSpringWithDamping: 0.78, initialSpringVelocity: 0,
                               options: [.beginFromCurrentState, .allowUserInteraction]) {
                    v.transform = .identity
                    v.alpha = 1
                }
            }
            // Typing works right away; the keys finish settling under the finger.
            isUserInteractionEnabled = true
        }
    }

    // MARK: - Model state → keys

    /// Re-reads the model's key state and updates only what changed. Called whenever the model reports a change.
    func refresh() {
        let isSearching = model.mode == .emojiSearch
        let isEditing = model.draft != nil // return makes a line there, whatever it does in the app
        let now = Snapshot(page: model.page, shift: model.shift, showsGlobe: model.showsGlobe,
                           returnLabel: isSearching ? Strings.Key.backToEmoji : isEditing ? Strings.Key.returnKey : model.returnLabel,
                           returnIsPrimary: !isSearching && !isEditing && model.returnIsPrimary, isSearching: isSearching)
        guard now != shown else { return }
        let old = shown
        shown = now
        if old?.page != now.page || old?.showsGlobe != now.showsGlobe || old?.isSearching != now.isSearching {
            rebuildKeys(for: now, announce: old != nil)
        }
        for (i, key) in keys.enumerated() { caps[i].configure(key: key, face: face(for: key, in: now)) }
        showPressed()
    }

    private func rebuildKeys(for state: Snapshot, announce: Bool) {
        rows = Layouts.rows(page: state.page).map { row in state.showsGlobe ? row : row.filter { $0 != .globe } }
        if state.isSearching { rows.removeFirst() }
        keys = rows.flatMap { $0 }
        keyCharacters = keys.map { key in
            guard case .character(let c) = key, c.count == 1 else { return nil }
            return Character(c.lowercased())
        }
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
        // A page switch replaces every key VoiceOver knows about.
        if announce { UIAccessibility.post(notification: .layoutChanged, argument: nil) }
    }

    private func face(for key: Key, in s: Snapshot) -> KeyFace {
        switch key {
        case .character(let c):
            let text = s.page == 0 && s.shift != .off ? c.uppercased() : c
            return KeyFace(text: text, isCharacterFont: true, fill: .character, accessibilityLabel: text)
        case .shift:
            return KeyFace(symbol: s.shift == .off ? "shift" : s.shift == .once ? "shift.fill" : "capslock.fill",
                           tint: s.shift == .off ? .text : .onAccent,
                           fill: s.shift == .off ? .special : .primary, // active: a filled key, like iOS
                           underline: s.shift == .locked,
                           isSelected: s.shift != .off, accessibilityLabel: Strings.Key.shift)
        case .backspace:
            return KeyFace(symbol: "delete.left", accessibilityLabel: Strings.Key.delete)
        case .page(_, let label):
            return KeyFace(text: label, accessibilityLabel: label)
        case .globe:
            return KeyFace() // the UIButton on top draws the symbol and is the accessibility element
        case .emoji:
            return KeyFace(symbol: "face.smiling", accessibilityLabel: Strings.Key.emoji)
        case .space:
            return KeyFace(text: Strings.Key.space, tint: .secondary, fill: .character, accessibilityLabel: Strings.Key.space)
        case .period:
            return KeyFace(text: ".", isCharacterFont: true, fill: .character, accessibilityLabel: Strings.Key.period)
        case .returnKey:
            // ⏎ icon; a send/go/search field still gets the accent fill.
            return KeyFace(symbol: "return.left", tint: s.returnIsPrimary ? .onAccent : .text,
                           fill: s.returnIsPrimary ? .primary : .special, accessibilityLabel: s.returnLabel)
        }
    }

    // MARK: - Layout (only on size or page changes)

    override func layoutSubviews() {
        super.layoutSubviews()
        guard needsKeyLayout || bounds.size != laidOutSize else { return }
        needsKeyLayout = false
        laidOutSize = bounds.size
        topInset = shown?.isSearching == true ? bounds.height / KeyboardTheme.keyRows : 0
        keyFrames = Layouts.frames(rows: rows, page: shown?.page ?? 0,
                                   in: CGSize(width: bounds.width, height: bounds.height - topInset),
                                   hGap: KeyboardTheme.horizontalGap, vGap: KeyboardTheme.verticalGap)
            .map { $0.offsetBy(dx: 0, dy: topInset) }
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
        // Letters page: a tap near a key's edge or between keys goes to the likelier letter (SwiftKey-style).
        // Symbol pages: plain nearest key.
        let index = (shown?.page ?? 0) == 0
            ? KeyTargeting.index(at: point, in: keyFrames, characters: keyCharacters,
                                 previous: model.characterBeforeCursor)
            : KeyHitResolver.index(at: point, in: keyFrames)
        return index.map { keys[$0] }
    }

    // MARK: - Touches

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        point.y >= topInset && super.point(inside: point, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            // A word being swiped is finished before anything else happens.
            endSwipe()
            // Rollover first, so the earlier key lands before this one acts (and a page switch it makes
            // applies before this touch is resolved).
            for key in tracker.flush() { commit(key) }
            // Another finger landed, so any hold still arming is a real press: act on it now, in order.
            for id in Array(unarmedHolds.keys) { armHold(id) }
            // A new touch ends a live backspace repeat for good (also a second backspace press, which then
            // starts its own fresh repeat); the first finger's later lift does nothing.
            if !tracker.endHolds(where: { $0 == .backspace }).isEmpty { model.backspacePressEnded() }
            // A key above may have switched to the emoji panel: then this touch has no key to land on.
            guard !isHidden, let key = key(at: touch.location(in: self)), key != .globe else { continue }
            model.keyFeedback(click: true)
            if key.isHeld {
                let id = ObjectIdentifier(touch)
                tracker.begin(id, on: key, mode: .hold)
                let timer = Task { [weak self] in
                    try? await Task.sleep(for: Self.holdArmingDelay)
                    guard !Task.isCancelled else { return }
                    self?.armHold(id, onlyIfStillHeld: true)
                }
                unarmedHolds[id] = (key, timer)
            } else {
                tracker.begin(ObjectIdentifier(touch), on: key, mode: .commitOnRelease)
                if case .character(let c) = key, Self.isLetter(c), model.canSwipe {
                    let start = swipePoint(touch)
                    swipe = (ObjectIdentifier(touch),
                             SwipeDetector(at: start, time: touch.timestamp, lastLetter: lastLetter), [start], [touch.timestamp])
                }
            }
        }
        showPressed()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        var changed = false
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if id == swipe?.id {
                follow(event?.coalescedTouches(for: touch) ?? [touch])
                if swipe?.detector.isSwipe == true { continue }
            }
            guard tracker.isPending(id), let key = key(at: touch.location(in: self)),
                  !key.isHeld, key != .globe else { continue }
            if tracker.move(id, to: key) { changed = true }
        }
        if changed { showPressed() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            let id = ObjectIdentifier(touch)
            if id == swipe?.id {
                follow([touch])
                endSwipe()
            }
            armHold(id) // a tap quicker than the arming delay still deletes once / toggles shift
            release(tracker.end(id))
        }
        showPressed()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if id == swipe?.id { endSwipe(cancelled: true) }
            if let unarmed = unarmedHolds.removeValue(forKey: id) {
                // Cancelled before it acted (e.g. a system edge swipe): nothing happened, nothing to undo.
                unarmed.timer.cancel()
                _ = tracker.cancel(id)
            } else {
                release(tracker.cancel(id))
            }
        }
        showPressed()
    }

    /// Drops every tracked touch without committing (e.g. the keyboard is going away).
    func cancelAllTouches() {
        endSwipe(cancelled: true)
        for (_, unarmed) in unarmedHolds { unarmed.timer.cancel() }
        unarmedHolds.removeAll()
        for key in tracker.cancelAll() { endHold(key) }
        showPressed()
    }

    /// Performs a hold key's press action if it hasn't run yet.
    private func armHold(_ id: ObjectIdentifier, onlyIfStillHeld: Bool = false) {
        guard let unarmed = unarmedHolds.removeValue(forKey: id) else { return }
        unarmed.timer.cancel()
        if onlyIfStillHeld && !tracker.isHeld(id) { return }
        switch unarmed.key {
        case .backspace:
            model.backspacePressBegan()
        case .shift:
            model.tapShift()
            model.shiftHoldBegan()
        default:
            break
        }
    }

    private func release(_ release: TouchRollover<ObjectIdentifier, Key>.Release) {
        switch release {
        case .commit(let key): commit(key)
        case .endHold(let key): endHold(key)
        case .none: break
        }
    }

    private func endHold(_ key: Key) {
        switch key {
        case .backspace: model.backspacePressEnded()
        case .shift:
            var letterPressed = false
            if case .character(let c) = tracker.pendingKey { letterPressed = Self.isLetter(c) }
            model.shiftHoldEnded(letterPressed: letterPressed)
        default: break
        }
    }

    private func commit(_ key: Key) {
        switch key {
        case .character(let c):
            model.type(c)
            if Self.isLetter(c) { lastLetter = ProcessInfo.processInfo.systemUptime }
        case .space: model.space()
        case .period: model.type(".")
        case .returnKey: model.returnKey()
        case .page(let page, _): model.showPage(page)
        case .emoji: model.showEmoji()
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

    // MARK: - Swiping

    private static func isLetter(_ s: String) -> Bool { s.utf8.count == 1 && s.utf8.allSatisfy { 97...122 ~= $0 | 0x20 } }

    /// In key widths.
    private func swipePoint(_ touch: UITouch) -> SIMD2<Float> {
        let point = touch.location(in: self), unit = max(1, bounds.width / 10)
        return SIMD2(Float(point.x / unit), Float(point.y / unit))
    }

    /// Where the letters are, in key widths; nil if one is missing.
    private var swipeLayout: SwipeLayout? {
        let unit = max(1, bounds.width / 10)
        let centers = "abcdefghijklmnopqrstuvwxyz".compactMap { letter in
            keyCharacters.firstIndex(of: letter).map {
                SIMD2(Float(keyFrames[$0].midX / unit), Float(keyFrames[$0].midY / unit))
            }
        }
        return centers.count == 26 ? SwipeLayout(centers: centers) : nil
    }

    private func follow(_ touches: [UITouch]) {
        guard var swipe else { return }
        self.swipe = nil // so the arrays grow in place
        let was = swipe.detector.isSwipe
        for touch in touches {
            let point = swipePoint(touch)
            _ = swipe.detector.move(to: point, time: touch.timestamp)
            swipe.path.append(point)
            swipe.times.append(touch.timestamp)
        }
        guard swipe.detector.isSwipe else { return self.swipe = swipe }
        if !was {
            guard tracker.isPending(swipe.id), let layout = swipeLayout else { return }
            _ = tracker.cancel(swipe.id) // no longer a tap
            showPressed()
            model.swipeBegan(on: layout)
        }
        self.swipe = swipe
        drawTrail()
        model.swipeMoved(swipe.path, swipe.times)
    }

    private func endSwipe(cancelled: Bool = false) {
        guard let swipe else { return }
        self.swipe = nil
        guard swipe.detector.isSwipe else { return }
        if UIAccessibility.isReduceMotionEnabled { CATransaction.setDisableActions(true) }
        trail.opacity = 0
        if cancelled { model.swipeCancelled() } else { model.swipeEnded(swipe.path, swipe.times) }
    }

    /// The last third of a second of the path.
    private func drawTrail() {
        guard let swipe, let now = swipe.times.last else { return }
        let unit = bounds.width / 10
        let first = swipe.times.firstIndex { now - $0 < Design.Time.trailLength } ?? 0
        let path = CGMutablePath()
        path.addLines(between: swipe.path[first...].map { CGPoint(x: CGFloat($0.x) * unit, y: CGFloat($0.y) * unit) })
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trail.strokeColor = KeyboardTheme.accent.resolvedColor(with: traitCollection).withAlphaComponent(Design.Opacity.trail).cgColor
        trail.path = path
        trail.opacity = 1
        CATransaction.commit()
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
        let isDark = traits.userInterfaceStyle == .dark
        popupBubble.backgroundColor = KeyboardTheme.popup.resolvedColor(with: traits).cgColor
        popupBubble.shadowColor = UIColor.black.cgColor
        // Light: the near-white bubble sits over white keys, so it needs a clearly visible shadow.
        popupBubble.shadowOpacity = isDark ? 0.35 : 0.18
        popupBubble.shadowRadius = isDark ? 4 : 6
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
