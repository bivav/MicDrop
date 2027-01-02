import AppKit
import DictationCore
import SwiftUI

@MainActor
final class TalkModel: ObservableObject {
    enum State: Equatable { case hidden, starting, listening, writing, working(Material.Kind), message(String, good: Bool) }
    @Published var state = State.hidden
    @Published var locked = false
    /// What was said so far, while the shortcut is held.
    @Published var heard = ""
    /// Mochi falls first, then there are words in its place.
    @Published var waits = false
    /// The label is on the left of the pointer, because there is no room on the right.
    @Published var flipped = false

    /// Whether there is something to say.
    var speaks: Bool {
        switch state {
        case .hidden, .starting: false
        case .listening: !heard.isEmpty
        case .writing, .working, .message: true
        }
    }
}

/// A few words next to the pointer: what is being said while the shortcut is held, then "Writing...", and what happened
/// when that can't be seen. After a tap there are none while it listens, because then the pointer itself shows it: it is Mochi.
/// It never takes the keyboard or the mouse.
@MainActor
final class PointerNote: NSObject {
    /// The window has the pointer on its left or right edge, this far above its bottom.
    static let size = NSSize(width: 480, height: 146), pointer: CGFloat = 60

    let model = TalkModel()
    private var panel: NSPanel
    private var link: CADisplayLink?
    private var hide: DispatchWorkItem?
    private var away: DispatchWorkItem?
    private var label = CGSize.zero
    private var told: DispatchWorkItem?
    /// How far Mochi is from its usual place, see `MochiPointer.beside`.
    var beside: () -> CGFloat = { 0 }

    override init() {
        panel = Self.window()
        super.init()
        panel.contentView = NSHostingView(rootView: NoteView(model: model) { [weak self] in self?.label = $0; self?.follow() })
    }

    private static func window() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver // also above menus, like the pointer
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = NSWindow.everywhere
        return panel
    }

    /// The same words in a new window, because macOS doesn't show the old one any more.
    func renew() {
        let old = panel
        panel = Self.window()
        panel.contentView = old.moveContentOut()
        old.orderOut(nil)
        link?.invalidate(); link = nil
        if model.speaks { appear() }
    }

    func show(_ state: TalkModel.State, for seconds: Double? = nil) {
        hide?.cancel()
        if state == .starting { model.heard = "" }
        model.waits = model.state == .listening && MochiPointer.drops
        model.state = state
        guard model.speaks else { // once it has faded
            away?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil); self?.link?.invalidate(); self?.link = nil }
            away = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
            return
        }
        appear()
        guard let seconds else { return }
        let work = DispatchWorkItem { [weak self] in self?.show(.hidden) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// The words so far, next to Mochi.
    func hear(_ text: String) {
        guard model.state == .listening, !text.isEmpty else { return }
        told?.cancel()
        model.heard = text
        appear()
    }

    /// The same place, for what there is to say while it goes on listening by itself. Nil: nothing any more.
    func tell(_ text: String?, for seconds: Double? = nil) {
        guard let text else { if model.state == .listening, !model.heard.isEmpty { told?.cancel(); model.heard = ""; show(.listening) }; return }
        hear(text)
        guard let seconds else { return }
        let work = DispatchWorkItem { [weak self] in self?.tell(nil) }
        told = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func appear() {
        away?.cancel()
        follow()
        guard link == nil || !panel.isVisible else { return }
        panel.orderFrontRegardless()
        link?.invalidate()
        link = panel.contentView?.displayLink(target: self, selector: #selector(follow))
        link?.add(to: .main, forMode: .common)
    }

    /// On the right of the pointer, or on the left where there is no room. Never outside the screen.
    @objc private func follow() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.withPointer?.frame else { return }
        // The words that are said keep their side while they grow
        let live = model.state == .listening, tip = live ? MochiPointer.place(for: mouse, in: screen, beside: beside()) : mouse
        let needed = live ? NoteView.beside + NoteView.widest : NoteView.under + label.width
        let flipped = tip.x + needed + 6 > screen.maxX
        if model.flipped != flipped { model.flipped = flipped }
        var y = max(screen.minY - NoteView.low + 5, tip.y - Self.pointer)
        if live { y = min(y, screen.maxY - NoteView.high - label.height - 5) }
        panel.setFrameOrigin(NSPoint(x: flipped ? tip.x - Self.size.width : tip.x, y: y))
    }

    /// Whether macOS shows it where the user is now, for the self-test.
    var isOnScreen: Bool { panel.isReallyOnScreen }
}

struct NoteView: View {
    /// From the arrow's tip, or from the middle of Mochi, to the label.
    static let under: CGFloat = 18, beside = MochiLayer.size + 10
    /// The same from the bottom of the window.
    static let low = PointerNote.pointer - 17 - 13, high = PointerNote.pointer - 16
    /// The widest that the words being said get, with the space around them.
    static let widest: CGFloat = 320

    @ObservedObject var model: TalkModel
    var onSize: (CGSize) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let live = model.state == .listening, side: Edge.Set = model.flipped ? .trailing : .leading
        ZStack(alignment: model.flipped ? .bottomTrailing : .bottomLeading) {
            Color.clear
            if model.speaks {
                // By value, so they keep their last words while they fade
                if live {
                    Caption(text: model.heard, still: still)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSize($0) }
                        .transition(appearing)
                        .padding(side, Self.beside).padding(.bottom, Self.high)
                } else {
                    Label(state: model.state, still: still)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSize($0) }
                        .transition(appearing)
                        .padding(side, model.flipped ? Self.under - 8 : Self.under).padding(.bottom, Self.low)
                }
            }
        }
        .animation(still ? .easeOut(duration: 0.15) : .spring(duration: 0.3, bounce: 0.25).delay(model.waits ? 0.2 : 0), value: model.state)
        .animation(still ? nil : .smooth(duration: 0.2), value: model.heard)
        .environment(\.colorScheme, .dark)
    }

    private var appearing: AnyTransition { still ? .opacity : .opacity.combined(with: .scale(scale: 0.6, anchor: model.flipped ? .trailing : .leading)) }

    /// What is being said. The newest words are still warm; after three lines the oldest move out at the top.
    private struct Caption: View {
        let text: String
        let still: Bool

        var body: some View {
            let warm = text.split(separator: " ").suffix(2).joined(separator: " "), cool = String(text.dropLast(warm.count))
            Tail(width: NoteView.widest - 26, height: 48) {
                Text("\(Text(verbatim: cool))\(Text(verbatim: warm).foregroundStyle(Look.voice))").contentTransition(.identity)
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(MacDesign.Color.noteText.onMac)
            .clipped()
            .mask { VStack(spacing: 0) { Color.clear.frame(height: 1.5); LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 2); Color.black } }
            .padding(.horizontal, 13).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(MacDesign.Color.note.onMac))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            .accessibilityElement(children: .combine)
        }
    }

    /// As wide as the words until there is a second line, and never higher than `height`: then only the end is seen.
    private struct Tail: Layout {
        let width: CGFloat, height: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let size = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
            return CGSize(width: size.height > 24 ? width : size.width, height: min(size.height, height))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading, proposal: ProposedViewSize(width: width, height: nil))
        }
    }

    private struct Label: View {
        let state: TalkModel.State
        let still: Bool

        var body: some View {
            HStack(spacing: 6) {
                switch state {
                case .hidden, .starting, .listening: EmptyView()
                case .writing: Busy(text: MacText.Note.writing, still: still)
                case .working(.selection): Busy(text: MacText.Note.workingOnSelection, still: still)
                case .working(.box): Busy(text: MacText.Note.workingOnBox, still: still)
                case .working(.nothing): Busy(text: MacText.Note.working, still: still)
                case .message(let text, let good):
                    Image(line: good ? .check : .triangleAlert, size: Design.Size.iconSmall)
                        .foregroundStyle(good ? Look.voice : Color.yellow)
                    Text(text)
                }
            }
            .lineLimit(1)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(MacDesign.Color.noteText.onMac)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .fixedSize()
            .background(Capsule().fill(MacDesign.Color.note.onMac))
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            .accessibilityElement(children: .combine)
        }
    }

    /// The words, with a warm light running over them and three dots that breathe.
    private struct Busy: View {
        let text: String
        let still: Bool

        var body: some View {
            TimelineView(.animation(paused: still)) { time in
                let t = still ? 0.5 : (time.date.timeIntervalSinceReferenceDate / 1.5).truncatingRemainder(dividingBy: 1), x = -0.5 + 2 * t
                let busy = MacDesign.Color.noteBusy.onMac
                HStack(spacing: 0) {
                    Text(text)
                    ForEach(0..<3) { dot in Text(".").opacity(still ? 1 : 0.3 + 0.7 * pow(max(0, sin((t - 0.13 * Double(dot)) * 2 * .pi)), 0.8)) }
                }
                .foregroundStyle(LinearGradient(colors: [busy, Look.voice, busy], startPoint: UnitPoint(x: x - 0.4, y: 0.5), endPoint: UnitPoint(x: x + 0.4, y: 0.5)))
            }
            .accessibilityLabel(text)
        }
    }
}
