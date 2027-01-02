import AppKit

/// While it listens, the pointer is Mochi, a small microphone. The place you point at is just off its upper left, where the arrow's tip was,
/// so clicking stays exact. It leans and looks where you move, and when you are done
/// it is a mic drop: it falls, bounces and lies there for a moment.
///
/// macOS only lets the app in front change the pointer, so the real one is hidden and Mochi is drawn in its place.
/// Hiding it from the background needs a call that Apple doesn't document. If that is ever gone, the arrow stays and
/// Mochi sits next to it.
@MainActor
final class MochiPointer: NSObject {
    /// Mochi's middle when the arrow's tip is here. It never goes over the edge of the screen: it is the only sign that it listens.
    /// `beside`: so far from it on both sides, because the arrow is there too.
    nonisolated static func place(for tip: NSPoint, in screen: NSRect?, beside: CGFloat = 0) -> NSPoint {
        let place = NSPoint(x: tip.x + 0.75 * MochiLayer.size + beside, y: tip.y - 0.85 * MochiLayer.size - beside), room = MochiLayer.size + 3
        guard let screen else { return place }
        return NSPoint(x: min(place.x, screen.maxX - room), y: max(place.y, screen.minY + room))
    }

    /// Whether there is a mic drop. With "Reduce motion" on it is only gone.
    static var drops: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// It is on the floor now, and touches it again so many seconds later.
    var lands: ((Double) -> Void)?
    private var panel: NSPanel
    private let mochi = MochiLayer()
    private var motion = WaveMotion()
    private var link: CADisplayLink?
    private var hidden = false
    /// It listens by itself, maybe for a while, so the mouse stays an ordinary one with Mochi next to it.
    var keepsArrow = false
    /// How far Mochi is from its usual place now.
    var beside: CGFloat { isShown && !hidden ? 18 : 0 }
    private var level: CGFloat = 0
    private var swing = Swing(), eyes = CGVector.zero
    private var last: (time: Double, mouse: NSPoint)?
    private var shownAt = 0.0
    private var goneAt: Double?
    private var fall = Fall()
    private var awake = 0.0
    private(set) var isShown = false
    /// For its pictures: behind all windows, and the arrow stays.
    private let behind: Bool
    /// The microphone really listens now: Mochi wakes up.
    var hears = false
    /// macOS didn't show it, so it has a new window now. The others of this app need one too.
    var onRenew: () -> Void = {}
    /// That one isn't shown either.
    var onUnseen: () -> Void = {}
    private var watch: WindowWatch?

    /// `isSeen`: whether macOS shows this window, for tests.
    init(behind: Bool = false, isSeen: @escaping (NSWindow) -> Bool = { $0.isReallyOnScreen }) {
        self.behind = behind
        let side = MochiLayer.side
        panel = Self.window(behind)
        super.init()
        watch = WindowWatch(isSeen: { [weak self] in self.map { isSeen($0.panel) } ?? true },
                            renew: { [weak self] in self?.renew(); self?.onRenew() }, giveUp: { [weak self] in self?.onUnseen() })
        let view = NSView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        view.wantsLayer = true
        mochi.position = CGPoint(x: side / 2, y: side / 2)
        view.layer?.addSublayer(mochi)
        panel.contentView = view
        DispatchQueue.global(qos: .utility).async { _ = MochiPainter.shared } // ready before the first press
    }

    private static func window(_ behind: Bool) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: MochiLayer.side, height: MochiLayer.side), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = behind ? .normal : .screenSaver // also above menus
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = NSWindow.everywhere
        return panel
    }

    private var still: Bool { !Self.drops }

    func show() {
        guard !isShown else { return }
        isShown = true
        NSAnimationContext.runAnimationGroup { $0.duration = 0; panel.animator().alphaValue = 1 } // also when it is just leaving
        hidden = !behind && !keepsArrow && MochiPainter.shared != nil && Background.allowed && CGDisplayHideCursor(CGMainDisplayID()) == .success
        level = 0; goneAt = nil; last = nil; swing = Swing(); eyes = .zero; awake = 0; motion = WaveMotion()
        shownAt = CACurrentMediaTime()
        tick()
        appear()
        watch?.start()
    }

    private func appear() {
        if behind { panel.orderBack(nil) } else { panel.orderFrontRegardless() }
        link?.invalidate()
        link = panel.contentView?.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    /// The same Mochi in a new window.
    func renew() {
        let old = panel
        panel = Self.window(behind)
        panel.setFrameOrigin(old.frame.origin)
        panel.contentView = old.moveContentOut()
        old.orderOut(nil)
        if isShown { appear() } else { stop() }
    }

    /// The arrow is back at once, and Mochi falls down behind it. The floor is a little below, or the edge of the screen.
    func hide() {
        guard isShown else { return }
        isShown = false
        watch?.stop()
        if hidden { CGDisplayShowCursor(CGMainDisplayID()); hidden = false }
        level = 0; hears = false
        if still { stop(); return }
        let time = CACurrentMediaTime(), middle = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        let edge = NSScreen.screens.first { $0.frame.contains(middle) }?.frame.minY
        fall = Fall(floor: edge.map { (middle.y - $0) / MochiLayer.size - 1.05 } ?? Fall.deepest)
        goneAt = time
        DispatchQueue.main.asyncAfter(deadline: .now() + fall.landing) { [weak self] in if let self, self.goneAt == time { self.lands?(self.fall.bounce) } }
        // Also when there are no more ticks, for example because the screen went to sleep
        DispatchQueue.main.asyncAfter(deadline: .now() + fall.end + 0.1) { [weak self] in if let self, self.goneAt == time { self.stop() } }
    }

    /// Nobody said anything, so there is no mic drop: it is only gone.
    func leave() {
        guard isShown else { return }
        isShown = false
        if hidden { CGDisplayShowCursor(CGMainDisplayID()); hidden = false }
        level = 0; hears = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in MainActor.assumeIsolated { if let self, !self.isShown, self.goneAt == nil { self.stop() } } }
    }

    private func stop() {
        link?.invalidate(); link = nil
        goneAt = nil
        panel.orderOut(nil)
    }

    /// Mid mic drop, for the self-test.
    var isFalling: Bool { goneAt != nil }
    /// Whether macOS shows it where the user is now, for the self-test.
    var isOnScreen: Bool { panel.isReallyOnScreen }
    var window: Int { panel.windowNumber }

    func swell(_ level: Float) { if isShown { self.level = CGFloat(level) } }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        motion.step(to: level, at: now)
        mochi.sharpness(panel.screen?.backingScaleFactor ?? 2)
        var look = MochiLook()
        look.time = Float(now - shownAt); look.phase = Float(motion.phase)
        if let goneAt {
            let t = now - goneAt
            guard t < fall.end else { stop(); return }
            let now = fall.at(t), fade = max(0, min(1, (t - fall.end + 0.22) / 0.22))
            look.gone = Float(max(t, 0.001)); look.awake = Float(max(0, awake - t * 8))
            look.lean = Float(0.7 * swing.angle * max(0, 1 - t / fall.landing) + now.lean); look.squash = Float(now.squash)
            look.opacity = Float(1 - fade * fade * (3 - 2 * fade))
            mochi.pose(look, at: now.place, voice: motion.level)
            return
        }
        let mouse = NSEvent.mouseLocation, dt = max(0, min(0.05, now - (last?.time ?? now)))
        if let last, dt > 0, !still {
            let across = (mouse.x - last.mouse.x) / dt, up = (mouse.y - last.mouse.y) / dt, follow = 1 - exp(-dt * 8)
            swing.step(across, dt)
            eyes.dx += (max(-1, min(1, across / 400)) - eyes.dx) * follow
            eyes.dy += (max(-1, min(1, up / 400)) - eyes.dy) * follow
        }
        last = (now, mouse)
        if hears { awake = still ? 1 : min(1, awake + dt / 0.22) }
        look.awake = Float(awake); look.lean = Float(0.7 * swing.angle); look.eyes = SIMD2(Float(eyes.dx), Float(eyes.dy))
        if still { look.time = 0; look.phase = 0 }
        // It comes in like something soft that lands: a little too large, then right
        let t = still ? 1 : min(1, (now - shownAt) / 0.38), scale = 0.35 + 0.65 * (1 - pow(1 - t, 3)) + sin(t * .pi) * 0.14
        mochi.pose(look, scale: scale) { still ? 0.5 * motion.level(ago: 0) : motion.level(ago: $0) }
        let place = Self.place(for: mouse, in: NSScreen.withPointer?.frame, beside: beside)
        panel.setFrameOrigin(NSPoint(x: place.x - MochiLayer.side / 2, y: place.y - MochiLayer.side / 2))
    }

    /// Whether the arrow is on the screen now, for the self-test.
    static var arrowIsVisible: Bool? { Background.isVisible.map { $0() != 0 } }

    private enum Background {
        private typealias Connection = @convention(c) () -> Int32
        private typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        private static func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) } }

        static let isVisible = find("CGCursorIsVisible", (@convention(c) () -> UInt32).self)
        static let allowed: Bool = {
            guard let connection = find("CGSMainConnectionID", Connection.self), let set = find("CGSSetConnectionProperty", SetProperty.self) else { return false }
            return set(connection(), connection(), "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
        }()
    }
}
