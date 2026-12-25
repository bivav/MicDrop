import AppKit
import DictationCore
import SwiftUI

/// The settings and what you said. A click on the mic in the menu bar opens it, and so does opening the app again. A click
/// anywhere else closes it. It takes the keyboard only for the search and the key box, after a click.
@MainActor
final class Card {
    static let margin: CGFloat = 8
    /// Room for the shadow when the card stands at the bottom.
    static let below: CGFloat = 34
    static let panelSize = NSSize(width: 460, height: 640)

    let model = CardModel()
    private let panel: GlassPanel
    private var follow: Timer?
    private var outside: Any?
    private var away: DispatchWorkItem?
    private var size = CGSize.zero
    private(set) var closedAt = Date.distantPast
    var onOpen: () -> Void = {}
    var onClose: () -> Void = {}

    init(choices: ChoiceStore, setup: SetupModel) {
        panel = GlassPanel(contentRect: NSRect(origin: .zero, size: Self.panelSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.title = Strings.App.name
        panel.collectionBehavior = NSWindow.everywhere
        panel.contentView = NSHostingView(rootView: CardWindow(model: model, choices: choices, setup: setup) { [weak self] in self?.size = $0 })
        model.takeKeyboard = { [weak self] in self?.panel.makeKey() }
    }

    /// Under the mic in the menu bar when that is on the screen you are on, or else at the bottom of the screen.
    func open(under icon: NSRect?, clips: Bool = false) {
        guard !model.isOpen else { return }
        model.showsClips = clips
        away?.cancel()
        place(under: icon)
        onOpen()
        panel.orderFrontRegardless()
        model.isOpen = true
        // The window is larger than the card: clicks next to the card belong to the app below
        follow = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let inside = NSMouseInRect(NSEvent.mouseLocation, self.frame, false)
                if self.panel.ignoresMouseEvents == inside { self.panel.ignoresMouseEvents = !inside }
            }
        }
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    }

    func close() {
        guard model.isOpen else { return }
        follow?.invalidate(); follow = nil
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
        panel.ignoresMouseEvents = true
        model.isOpen = false
        closedAt = Date()
        model.resetCard()
        onClose()
        if panel.isKeyWindow { panel.orderOut(nil); return } // gives the keyboard back at once
        let work = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        away = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    /// The glass itself, on the screen.
    var frame: NSRect {
        NSRect(x: panel.frame.midX - size.width / 2, y: model.hangs ? panel.frame.maxY - Self.margin - size.height : panel.frame.minY + Self.below,
               width: size.width, height: size.height)
    }

    var isOnScreen: Bool { panel.isReallyOnScreen }
    /// After a click in the search or the key box.
    var hasKeyboard: Bool { panel.isKeyWindow }

    private func place(under icon: NSRect?) {
        guard let screen = NSScreen.withPointer else { return }
        let area = screen.visibleFrame, half = CardWindow.width / 2 + 10
        model.hangs = icon.map { screen.frame.intersects($0) } ?? false
        let x = model.hangs ? min(max(icon!.midX, area.minX + half), area.maxX - half) : area.midX
        let y = model.hangs ? min(icon!.minY, screen.frame.maxY - screen.safeAreaInsets.top) - Self.panelSize.height : area.minY - Self.below + Self.margin
        panel.setFrame(NSRect(x: x - Self.panelSize.width / 2, y: y, width: Self.panelSize.width, height: Self.panelSize.height), display: true)
    }
}

/// macOS draws the bright edge and the bending of Liquid Glass only in the window that has the keyboard. The card doesn't
/// take it, so it says that it looks active. Apple doesn't document these names; without them the glass is only flatter.
final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    @objc(_hasActiveAppearance) dynamic func looksActive() -> Bool { true }
    @objc(_hasKeyAppearance) dynamic func looksKey() -> Bool { true }
    @objc(_hasMainAppearance) dynamic func looksMain() -> Bool { true }
}
