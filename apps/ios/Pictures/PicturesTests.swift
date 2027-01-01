import SwiftUI
import XCTest
import DictationCore
@testable import MicDrop

/// Draws every scene in `shared/pictures/scenes.json` to `$PICTURES_OUT`. `tools/pictures/compare.py` compares them
/// with the approved ones. Compiles the keyboard's own sources, with `PICTURES` set so scenes can be staged.
@MainActor
final class PicturesTests: XCTestCase {
    private struct Scenes: Decodable {
        struct Content: Decodable {
            struct Entry: Decodable { let text: String; let seconds: Double }
            let history: [Entry]
            let clipboardFavourites: [String], clipboardRecent: [String], dictionaryYours, dictionaryLearned: [String]
        }
        let keyboard: [String], app: [String], ios: [String], content: Content
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../..")
    private var window: UIWindow!
    private var scenes: Scenes!
    private var keyboardContent: KeyboardModel.SceneContent!
    private var output: URL!

    override func setUp() async throws {
        let environment = ProcessInfo.processInfo.environment
        output = URL(fileURLWithPath: environment["PICTURES_OUT"] ?? NSTemporaryDirectory() + "pictures")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let json = try Data(contentsOf: Self.root.appending(path: "shared/pictures/scenes.json"))
        scenes = try JSONDecoder().decode(Scenes.self, from: json)
        struct ForKeyboard: Decodable { let content: KeyboardModel.SceneContent }
        keyboardContent = try JSONDecoder().decode(ForKeyboard.self, from: json).content
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        window = UIWindow(windowScene: scene)
        window.windowLevel = .alert
    }

    /// The last page would stay behind the next test's scenes, and their glass takes on its light.
    override func tearDown() async throws {
        window.isHidden = true
        window.rootViewController = nil
    }

    func testKeyboard() async throws {
        for name in scenes.keyboard {
            let controller = KeyboardViewController()
            let panel = UIViewController()
            // Stands in for the panel iOS draws behind the keys.
            panel.view.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 1)
                : UIColor(red: 0.82, green: 0.83, blue: 0.85, alpha: 1) }
            panel.addChild(controller)
            controller.view.frame = CGRect(x: 0, y: 0, width: 393, height: KeyboardTheme.totalHeight)
            panel.view.addSubview(controller.view)
            controller.didMove(toParent: panel)
            show(panel, size: controller.view.frame.size, dark: name.hasSuffix("-dark"))
            try await settle()
            controller.stage(name, keyboardContent)
            if controller.stagedHeight != controller.view.frame.height {
                controller.view.frame.size.height = controller.stagedHeight
                window.frame.size = controller.view.frame.size
                window.layoutIfNeeded()
            }
            try await settle()
            try save(name)
        }
    }

    func testApp() async throws {
        let store = try XCTUnwrap(HistoryStore.shared(), "sign the app to run locally, so it has its App Group")
        AppSettings.save(.balanced)
        for name in scenes.app + scenes.ios {
            var model = AppModel()
            model.keyboardEnabled = true
            try store.clear()
            AppSettings.save(keepsHistory: !name.hasPrefix("history-off"))
            var view: AnyView
            switch name {
            case "setup", "setup-dark": view = AnyView(HomeView())
            case "home", "home-dark", "home-large":
                (model.micGranted, model.fullAccess, model.maskedKey) = (true, true, Self.madeUpKey)
                view = AnyView(HomeView())
                if name == "home-large" { view = AnyView(view.dynamicTypeSize(.accessibility3)) }
            case "history-empty", "history-off-empty": view = AnyView(HistoryView())
            case "history", "history-open", "history-off":
                let newest = try fill(store, heard: name == "history-open" ? "um so running late, be there in like ten minutes" : nil)
                view = AnyView(HistoryView(opened: name == "history-open" ? newest : nil))
            case "settings":
                model.maskedKey = Self.madeUpKey
                view = AnyView(SettingsView())
            case "dictionary", "dictionary-dark", "dictionary-empty":
                if name != "dictionary-empty" { try save(names: scenes.content.dictionaryYours, learned: scenes.content.dictionaryLearned) }
                view = AnyView(SettingsView(showsDictionary: true))
            case "settings-advanced":
                model.maskedKey = Self.madeUpKey
                view = AnyView(SettingsView(showsAdvanced: true))
            case "copies", "copies-asked", "copies-asked-empty", "copies-off", "copies-named":
                model = AppModel(copies: try copies(name))
                view = AnyView(ClipboardView())
            case "copies-add": view = AnyView(NewText(opensKeyboard: false) { _, _ in })
            case "key-entry": view = AnyView(SettingsView(asksForKey: true))
            default: return XCTFail("no such scene: \(name)")
            }
            defer { try? FileManager.default.removeItem(at: Self.folder) }
            let controller = UIHostingController(rootView: view.tint(AppTheme.accent).environment(model))
            show(controller, size: CGSize(width: 393, height: name == "settings-advanced" ? 1150 : 852), dark: name.hasSuffix("-dark")) // down to where it opens
            try await settle()
            try save(name)
            try save(names: [], learned: [])
        }
        AppSettings.save(keepsHistory: true)
        try store.clear()
    }

    /// `learned`: the most used first.
    private func save(names: [String], learned: [String]) throws {
        let store = try XCTUnwrap(LearnedWordsStore.shared())
        try store.clear()
        for (i, word) in learned.enumerated() { for _ in 0...(learned.count - i) { _ = try store.learn(word, isComplete: true) } }
        let defaults = try XCTUnwrap(UserDefaults.appGroup)
        var settings = AppSettings.load(from: defaults)
        settings.names = names
        settings.save(to: defaults)
    }

    private struct NothingCopied: PhoneClipboard {
        let changeCount = 0, hasStrings = false
        func text() -> CopyRead { CopyRead(text: nil, wasAsked: false) }
    }

    private static let folder = FileManager.default.temporaryDirectory.appending(path: "pictures-copies")

    /// Fixed dates here, too. Nothing is there on the first page of who never turned it on, and where iOS asked first.
    private func copies(_ name: String) throws -> Copies {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "pictures")), store = ClipboardStore(directory: Self.folder)
        defaults.removePersistentDomain(forName: "pictures")
        var settings = AppSettings()
        settings.keepsClipboard = name != "copies-off"
        settings.save(to: defaults)
        PasteAccess(defaults: defaults).isAsked = name.hasPrefix("copies-asked")
        if ["copies", "copies-asked", "copies-named"].contains(name) {
            let now = Date(timeIntervalSince1970: 1_797_940_800)
            for (i, text) in (scenes.content.clipboardFavourites + scenes.content.clipboardRecent).reversed().enumerated() {
                try store.take(text, marker: "\(i)", now: now + Double(i) * 3600)
            }
            try store.change(now: now) { list in
                for text in scenes.content.clipboardFavourites.reversed() {
                    if let id = list.clips.first(where: { $0.text == text })?.id { list.setFavourite(id, true, now: now) }
                }
                let address = list.clips.first { $0.text == scenes.content.clipboardFavourites.first }
                if name == "copies-named", let address { list.setName(address.id, "Home address", now: now) }
            }
        }
        return Copies(store: store, clipboard: NothingCopied(), reader: CopyReader(boot: "pictures"), defaults: defaults)
    }

    private static let madeUpKey = APIKeyFormat.masked("sk-made-up-for-pictures")

    /// Fixed dates, so the rows always read the same. `heard`: what was said for the newest, which is returned.
    private func fill(_ store: HistoryStore, heard: String?) throws -> UUID? {
        var newest: UUID?
        let noon = Date(timeIntervalSince1970: 1_797_940_800)
        for (i, entry) in scenes.content.history.reversed().enumerated() {
            var record = try store.begin(mimeType: "audio/mp4", rawMode: false, now: noon + Double(i) * 3600)
            record.cleaned = entry.text
            record.raw = i == scenes.content.history.count - 1 ? heard ?? entry.text : entry.text
            record.duration = entry.seconds
            record.status = .done
            try store.update(record)
            newest = record.id
        }
        return newest
    }

    private func show(_ controller: UIViewController, size: CGSize, dark: Bool) {
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
    }

    private func settle() async throws { try await Task.sleep(for: .seconds(0.9)) }

    private func save(_ name: String) throws {
        func still(_ layer: CALayer) {
            layer.removeAllAnimations()
            layer.sublayers?.forEach(still)
        }
        still(window.layer)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try XCTUnwrap(image.pngData()).write(to: output.appending(path: name + ".png"))
    }
}
