import AppKit
import Carbon.HIToolbox
import Testing
@testable import MicDropMac

@MainActor
struct KeyLayoutTests {
    private func layouts() throws -> [String: Data] {
        let sources = try #require(TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource])
        return sources.reduce(into: [:]) { all, source in
            guard let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID), let layout = KeyLayout.layout(of: source) else { return }
            all[Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String] = layout
        }
    }

    @Test(arguments: [("US", 0, 8, 9), ("French", 12, 8, 9), ("Belgian", 12, 8, 9), ("German", 0, 8, 9), ("Dvorak", 0, 34, 47),
                      ("DVORAK-QWERTYCMD", 0, 8, 9), ("Turkish", 3, 9, 8), ("Russian", 0, 8, 9), ("Devanagari", 0, 8, 9)])
    func theLetterAndNotTheKey(name: String, a: CGKeyCode, c: CGKeyCode, v: CGKeyCode) throws {
        let layout = try #require(try layouts()["com.apple.keylayout." + name])
        #expect(KeyLayout.key(for: "a", in: layout) == a && KeyLayout.key(for: "c", in: layout) == c && KeyLayout.key(for: "v", in: layout) == v)
    }

    /// Whatever the keyboard, ⌘A is never ⌘Q or ⌘W.
    @Test func neverAnotherLetter() throws {
        let all = try layouts()
        #expect(all.count > 100)
        for (name, layout) in all {
            for letter in "acvz" where KeyLayout.key(for: letter, in: layout) != nil {
                #expect(KeyLayout.letter(on: KeyLayout.key(for: letter, in: layout)!, in: layout) == String(letter), "\(name)")
            }
        }
    }

    @Test func theKeyboardInUseHasThem() { #expect("acv".allSatisfy { KeyLayout.key(for: $0) != nil }) }
}

struct PlaceTests {
    /// Stand-ins for boxes: these are only compared, never asked.
    private let one = AXUIElementCreateApplication(1), two = AXUIElementCreateApplication(2)
    private func box(_ element: AXUIElement, app: pid_t = 9, label: String = "Message", editable: Material.Editable = .yes) -> Place {
        Place(app: app, focus: element, isBox: true, editable: editable, label: label)
    }

    @Test func intoTheBoxItStartedIn() {
        #expect(box(one).landing(now: box(one)) == .type)
        #expect(box(one).landing(now: box(two)) == .copy)
        #expect(box(one).landing(now: box(one, app: 8)) == .copy)
        #expect(box(one).landing(now: Place(app: 9, focus: two)) == .copy) // out of the box, onto the page
        #expect(box(one).landing(now: Place(app: 9)) == .copy)             // the app stopped answering
    }

    @Test func anotherChatInTheSameBox() {
        #expect(box(one, label: "Message to Sam").landing(now: box(one, label: "Message to Meera")) == .copy)
    }

    @Test func neverIntoAPasswordBox() {
        var secret = box(one); secret.isPassword = true
        #expect(box(one).landing(now: secret) == .copy)
        #expect(Place(app: 9).landing(now: secret) == .copy) // also when the app didn't say where it started
        #expect(secret.landing(now: secret) == .copy)
    }

    /// Nothing says that a box took the words, so they stay on the clipboard too.
    @Test func wordsAreNeverLost() {
        #expect(Place(app: 9).landing(now: Place(app: 9)) == .typeAndKeep)
        #expect(Place(app: 9, focus: one).landing(now: Place(app: 9, focus: two)) == .typeAndKeep)
        #expect(box(one, editable: .no).landing(now: box(one, editable: .no)) == .typeAndKeep) // Terminal
        #expect(box(one, editable: .unknown).landing(now: box(one, editable: .unknown)) == .typeAndKeep)
    }

    @Test func whenItStartedOutsideABox() {
        #expect(Place(app: 9, focus: one).landing(now: box(two)) == .copy) // picked while it was written
        #expect(Place(app: 9).landing(now: box(two)) == .type)            // the app only answers now
    }
}
