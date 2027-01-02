#if DEBUG || MICDROP_TESTING
import AppKit
import DictationCore
import SwiftUI

/// For ./pictures.sh: takes a picture of the card in every state, with made-up dictations. Behind the other windows,
/// without the shortcut, the real key or the real history.
@MainActor
final class DesignPictures: NSObject, NSApplicationDelegate {
    private let folder: URL
    private let only: String?

    init?(_ env: [String: String] = ProcessInfo.processInfo.environment) {
        guard let path = env["MICDROP_PICTURES_TO"] else { return nil }
        folder = URL(fileURLWithPath: path)
        only = env["MICDROP_PICTURE"]
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            if only == "note" { await notes(); NSApp.terminate(nil); return }
            if only == "words" { await spoken(); NSApp.terminate(nil); return }
            if only == "clear" { await clear(); NSApp.terminate(nil); return }
            if only == "mic" { await mics(); NSApp.terminate(nil); return }
            if only == "live" { await live(); NSApp.terminate(nil); return }
            if only == "hop" { await hop(); NSApp.terminate(nil); return }
            for look in [NSAppearance.Name.darkAqua, .aqua] {
                NSApp.appearance = NSAppearance(named: look)
                let name = look == .aqua ? "light" : "dark"
                await pages(name)
            }
            NSApp.terminate(nil)
        }
    }

    private func wanted(_ name: String) -> Bool { only.map { $0.isEmpty || name.contains($0) } ?? true }

    /// The card inside one window with a picture behind it, so nothing on the real screen is in the way.
    private func pages(_ look: String) async {
        let model = CardModel(), choices = ChoiceStore(defaults: nil), setup = SetupModel(secrets: SelfTest.FakeKey())
        model.entries = Self.entries
        setup.pretendReady()
        choices.now = Choices(english: true, shortening: .medium)
        for (behind, name) in [(false, "photo"), (true, "white")] {
            let window = GlassPanel(contentRect: NSRect(x: 0, y: 0, width: 620, height: 560), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .normal; window.hidesOnDeactivate = false
            window.contentView = NSHostingView(rootView: ZStack(alignment: .top) {
                Behind(plain: behind)
                CardWindow(model: model, choices: choices, setup: setup).padding(.top, 24)
            })
            window.orderBack(nil)
            await pause(0.6)
            func shoot(_ shot: String, after: Double = 0.6) async {
                guard wanted("\(look)-\(name)-\(shot)") else { return }
                await pause(after)
                capture(["-l\(window.windowNumber)"], "\(look)-\(name)-\(shot)")
            }
            model.isOpen = true
            await shoot("4-card")
            model.showsAdvanced = true
            await shoot("4-card-advanced")
            choices.listensInBoxes = true
            await shoot("4-card-advanced-listens")
            choices.typesAlong = true
            await shoot("4-card-advanced-along")
            choices.typesAlong = false
            choices.isDropped = true
            await shoot("4-card-advanced-dropped")
            choices.listensInBoxes = false
            model.showsAdvanced = false
            model.names = ["Lumbini", "Pashupatinath Temple", "Bhaktapur", "Keychron", "Mochi"]
            await shoot("4-card-names")
            model.showsNames = true
            await shoot("9-names")
            model.names = []
            await shoot("9-names-empty")
            model.showsNames = false
            model.picking = true
            await shoot("5-picking")
            model.picking = false; model.unusable = true; choices.shortcut = Shortcut(key: 61)
            await shoot("5-unusable")
            model.unusable = false; choices.shortcut = .end; model.searching = true; model.search = "poster"
            await shoot("6-search")
            model.resetCard(); setup.micAllowed = false
            await shoot("7-setup")
            setup.pretendReady(); model.showsClips = true
            await shoot("8-clipboard-off")
            choices.keepsClipboard = true
            await shoot("8-clipboard-empty")
            model.clips = Self.clips
            await shoot("8-clipboard")
            model.edit(Self.clips.recent[0])
            await shoot("8-clipboard-edit")
            model.stopEditing(); model.clipsAllowed = false
            await shoot("8-clipboard-asks")
            model.resetCard(); model.clipsAllowed = true; model.clips = ClipList(); choices.keepsClipboard = false; model.isOpen = false
            window.orderOut(nil)
        }
    }

    /// Mochi, the pointer: asleep, silent, louder and louder, and dropped; in its own size and larger, on three backgrounds.
    private func mics() async {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 660), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 660))
        view.wantsLayer = true
        for (row, color) in [NSColor(white: 0.12, alpha: 1), .white, NSColor(srgbRed: 0.2, green: 0.55, blue: 0.95, alpha: 1)].enumerated() { // not in shared/design: only behind the pictures
            let back = CALayer()
            back.frame = CGRect(x: 0, y: CGFloat(row) * 220, width: 1200, height: 220); back.backgroundColor = color.cgColor
            view.layer?.addSublayer(back)
            for (i, level) in [0, 0.03, 0.4, 0.65, 0.95, 0].enumerated() {
                for (large, x) in [(true, 60.0), (false, 150.0)] {
                    let mochi = MochiLayer(room: large ? 300 : MochiLayer.side)
                    mochi.position = CGPoint(x: Double(i) * 200 + x, y: Double(row) * 220 + (large ? 150 : 185))
                    view.layer?.addSublayer(mochi)
                    var look = MochiLook(); look.time = 0.6 + Float(i) * 0.1; look.phase = 1.3 + Float(i) * 1.7
                    if i == 0 { look.awake = 0 }; if i == 5 { look.gone = 1; look.awake = 0; look.lean = Float(Fall().at(1).lean) }; if i == 3 { look.eyes = [0.9, 0.4]; look.lean = 0.3 }
                    mochi.pose(look, scale: large ? 2.6 : 1) { level * (0.75 + 0.25 * cos($0 * 14)) } // louder a moment ago
                }
            }
        }
        window.contentView = view
        window.orderBack(nil)
        await pause(0.6)
        capture(["-l\(window.windowNumber)"], "mic")
        window.orderOut(nil)
    }

    /// The real pointer comes, wakes up, listens and is dropped, behind all windows. Pictures of only its own window, taken while it moves.
    private func hop() async {
        let pointer = MochiPointer(behind: true)
        var runs: [Process] = []
        func shoot(_ name: String) {
            let run = Process()
            run.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            run.arguments = ["-x", "-o", "-l\(pointer.window)", folder.appendingPathComponent("hop-\(name).png").path]
            try? run.run(); runs.append(run)
        }
        pointer.show(); await pause(0.05); shoot("1"); await pause(0.4); shoot("2-asleep")
        pointer.hears = true; await pause(0.5); shoot("3-awake")
        for i in 0..<30 { pointer.swell(Float(0.55 + 0.4 * sin(Double(i) * 0.9))); await pause(0.04); if i % 10 == 9 { shoot("4-loud-\(i / 10)") } }
        print("on the screen:", pointer.isOnScreen, "arrow still there:", MochiPointer.arrowIsVisible == true)
        let start = Date(); pointer.lands = { print("lands after \(String(format: "%.2f", Date().timeIntervalSince(start))) s, again \(String(format: "%.2f", $0)) s later") }
        pointer.hide(); shoot("5-drop-0"); for i in 1...8 { await pause(0.1); shoot("5-drop-\(i)") }
        await pause(0.8)
        runs.forEach { $0.waitUntilExit() }
        print("gone:", !pointer.isOnScreen)
    }

    private static let clips: ClipList = {
        var list = ClipList(), now = Date()
        for text in ["Order 48213", "Timi k gardai?", "Thanks, I'll get back to you today.", "https://example.com/menu", "12 Example Street, Kathmandu",
                     "Meeting moved to 3 pm on Friday, in the small room next to the kitchen. Bring the numbers from last month, and a printed copy for Sam"] {
            now += 1; list.add(text, now: now)
        }
        for clip in list.recent where clip.text.hasPrefix("Thanks") || clip.text.hasPrefix("12") { now += 1; list.setFavourite(clip.id, true, now: now) }
        return list
    }()

    private struct Mochi: NSViewRepresentable {
        let level: Double
        func makeNSView(context: Context) -> NSView {
            let view = NSView(), mochi = MochiLayer()
            view.wantsLayer = true
            view.layer?.addSublayer(mochi)
            var look = MochiLook(); look.phase = 3; look.time = 0.6
            mochi.pose(look) { level * (0.75 + 0.25 * cos($0 * 14)) }
            return view
        }
        func updateNSView(_ view: NSView, context: Context) {}
    }

    /// The words while they are said, next to Mochi.
    private func spoken() async {
        let texts = ["Haan", "yaar kal ki meeting cancel kar do, main", "yaar kal ki meeting cancel kar do, main nahi aa paunga. parso shaam ko chhe baje milte hain",
                     "Can you make this reel in Hindi and send it to me by Friday? No, Thursday evening is better, because the client wants to see it once before we post it, and then we can still change the cover and the caption"]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 480), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HStack(spacing: 0) {
            ForEach([Color(white: 0.12), .white], id: \.self) { back in // not in shared/design: only behind the pictures
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(texts.indices, id: \.self) { i in
                        let model = { let m = TalkModel(); m.state = .listening; m.heard = texts[i]; return m }()
                        ZStack(alignment: .topLeading) {
                            Mochi(level: [0.2, 0.6, 0.8, 0.5][i]).frame(width: 1, height: 1)
                            NoteView(model: model).frame(width: 380, height: PointerNote.size.height).offset(y: PointerNote.pointer - PointerNote.size.height)
                        }
                        .offset(x: 45, y: 60).frame(width: 430, height: 120, alignment: .topLeading)
                    }
                }
                .background(back)
            }
        })
        window.orderBack(nil)
        await pause(0.7); capture(["-l\(window.windowNumber)"], "words")
        window.orderOut(nil)
    }

    /// The words next to the arrow.
    private func notes() async {
        let states: [TalkModel.State] = [.writing, .working(.selection), .message(MacText.Note.done, good: true), .message(MacText.Note.nothingHeard, good: false)]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HStack(spacing: 0) {
            ForEach([Color(white: 0.12), .white], id: \.self) { back in // not in shared/design: only behind the pictures
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(states.indices, id: \.self) { i in
                        let model = { let m = TalkModel(); m.state = states[i]; return m }()
                        ZStack(alignment: .topLeading) {
                            Image(nsImage: NSCursor.arrow.image).offset(x: -NSCursor.arrow.hotSpot.x, y: -NSCursor.arrow.hotSpot.y)
                            NoteView(model: model).frame(width: 330, height: PointerNote.size.height).offset(y: PointerNote.pointer - PointerNote.size.height)
                        }
                        .frame(height: 30, alignment: .topLeading)
                    }
                }
                .padding(20).frame(width: 380, height: 200, alignment: .topLeading).background(back)
            }
        })
        window.orderBack(nil)
        for i in 1...2 { await pause(i == 1 ? 0.7 : 0.35); capture(["-l\(window.windowNumber)"], "note-\(i)") }
        window.orderOut(nil)
    }

    /// "Clear" as it is, under the pointer, and asking.
    private func clear() async {
        for look in [NSAppearance.Name.darkAqua, .aqua] {
            let window = GlassPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 90), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.level = .normal; window.hidesOnDeactivate = false
            window.appearance = NSAppearance(named: look)
            window.contentView = NSHostingView(rootView: ZStack {
                LinearGradient(colors: [.indigo, .pink], startPoint: .leading, endPoint: .trailing)
                HStack(spacing: 26) { ClearLink(clear: {}); ClearLink(clear: {}, hovering: true); ClearLink(clear: {}, hovering: true, asking: true) }
                    .padding(18).glassEffect(.regular, in: .rect(cornerRadius: 22))
            })
            window.orderBack(nil)
            await pause(1.2)
            capture(["-l\(window.windowNumber)"], look == .aqua ? "clear-light" : "clear-dark")
            window.orderOut(nil)
        }
    }

    /// The real card, Mochi and words on the real screen, for five seconds. A plain sheet behind them hides everything else.
    private func live() async {
        let choices = ChoiceStore(defaults: nil), setup = SetupModel(secrets: SelfTest.FakeKey())
        setup.pretendReady()
        let card = Card(choices: choices, setup: setup), note = PointerNote(), pointer = MochiPointer()
        card.model.entries = Self.entries
        guard let screen = NSScreen.withPointer else { return }
        let area = screen.visibleFrame
        let sheet = NSPanel(contentRect: NSRect(x: area.midX - 310, y: area.minY, width: 620, height: 560), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        sheet.level = .floating
        sheet.collectionBehavior = NSWindow.everywhere
        sheet.contentView = NSHostingView(rootView: MeshGradient(width: 2, height: 2, points: [[0, 0], [1, 0], [0, 1], [1, 1]], colors: [.indigo, .cyan, .pink, .orange]))
        sheet.orderFrontRegardless()
        card.open(under: nil); await pause(0.7); capture(["-R\(Int(sheet.frame.minX)),\(Int(NSScreen.screens[0].frame.maxY - sheet.frame.maxY)),620,560"], "live-1-card")
        print("card on the screen:", card.isOnScreen, card.frame)
        card.close(); await pause(1)
        print("card gone:", !card.isOnScreen)
        // The sheet goes to the pointer, so only the sheet is in the pictures
        let at = NSEvent.mouseLocation
        sheet.setFrame(NSRect(x: at.x - 150, y: at.y - 200, width: 400, height: 300), display: true)
        let around = ["-C", "-R\(Int(at.x) - 100),\(Int(NSScreen.screens[0].frame.maxY - at.y) - 80),320,240"]
        pointer.show(); pointer.hears = true; pointer.swell(0.85); await pause(0.8); capture(around, "live-2-mochi")
        print("arrow hidden:", MochiPointer.arrowIsVisible == false)
        note.show(.listening); note.hear("yaar kal ki meeting cancel kar do"); await pause(0.5); capture(around, "live-2b-words")
        print("spoken words on the screen:", note.isOnScreen)
        pointer.hide(); note.show(.writing); await pause(0.12); capture(around, "live-3-mochi-leaves")
        await pause(0.6); capture(around, "live-4-writing")
        print("arrow back:", MochiPointer.arrowIsVisible == true, "words on the screen:", note.isOnScreen)
        note.show(.hidden); await pause(0.7)
        print("words gone:", !note.isOnScreen)
        sheet.orderOut(nil)
    }

    private struct Behind: View {
        var plain: Bool
        var body: some View {
            VStack(spacing: 0) {
                HStack { Text("Notes").bold(); Text("File"); Text("Edit"); Spacer(); Image(line: .mic); Text("3:31 PM") } // not in shared/design: only behind the pictures
                    .font(.system(size: 13)).padding(.horizontal, 14).frame(height: 30)
                Text(String(repeating: "Let's meet on Wednesday at six. ", count: 60)).font(.system(size: 14)).lineSpacing(4).padding(24)
                Spacer(minLength: 0)
            }
            .foregroundStyle(plain ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .frame(width: 620, height: 560, alignment: .top)
            .background {
                if plain { Color(nsColor: .textBackgroundColor) } else {
                    MeshGradient(width: 3, height: 2, points: [[0, 0], [0.5, 0], [1, 0], [0, 1], [0.5, 1], [1, 1]],
                                 colors: [.indigo, .blue, .cyan, .purple, .pink, .orange])
                }
            }
        }
    }

    private func capture(_ what: [String], _ name: String) {
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        run.arguments = ["-x", "-o"] + what + [folder.appendingPathComponent("\(name).png").path]
        try? run.run()
        run.waitUntilExit()
    }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private static let entries: [Entry] = {
        let hour = 3600.0
        let made: [(Double, Double, String, String)] = [
            (0.3, 9, "Okay so tell Sam to make the, uh, the poster by Thursday, because printing takes two days.", "Tell Sam to make the poster by Thursday, because printing takes two days."),
            (1.1, 4, "Mic drop, turn this into bullet points.", "• Sunday at 7 PM\n• Same link\n• Tell Meera before Friday"),
            (2.6, 6, "कल की मीटिंग कैंसिल कर दो, मैं नहीं आ पाऊँगा।", "Kal ki meeting cancel kar do, main nahi aa paunga."),
            (3.2, 22, "So I was thinking, um, about the newsletter, right, let's try Thursday for one month, and if it doesn't work we go back to Monday.", "Let's try sending the newsletter on Thursday for one month. If it doesn't work, we go back to Monday."),
            (25, 5, "Can you check if the poster is printed?", "Can you check if the poster is printed?"),
            (27, 7, "Please send me the final list of names by tonight, yeah, by tonight.", "Please send me the final list of names by tonight."),
        ]
        return made.compactMap { ago, seconds, said, typed in
            Entry(DictationRecord(createdAt: Date().addingTimeInterval(-ago * hour), duration: seconds, raw: said, cleaned: typed, status: .done, mimeType: "audio/mp4"))
        }
    }()
}
#endif
