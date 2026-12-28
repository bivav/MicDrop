import DictationCore
import UIKit
import XCTest

/// Mochi in the mic button, as it is on the screen.
@MainActor
final class MochiSeatTests: XCTestCase {
    private var window: UIWindow!
    private var model: KeyboardModel!
    private var stage: MochiStage!
    private var drops: [MochiDrop] = []

    private func show(isStill: Bool = false) throws {
        model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        stage = MochiStage(model: model, isStill: { isStill })
        stage.onDrop = { [weak self] in self?.drops.append($0) }
        window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.windowLevel = .alert
        window.frame = CGRect(x: 0, y: 0, width: 393, height: KeyboardTheme.totalHeight)
        window.overrideUserInterfaceStyle = .light
        let root = UIViewController()
        root.view.backgroundColor = .white
        window.rootViewController = root
        window.isHidden = false
        for view in [stage.seat, stage!] {
            view.frame = window.bounds
            root.view.addSubview(view)
        }
    }

    override func tearDown() async throws { window?.isHidden = true }

    private func start() { stage(as: "voice-starting") }

    private func stage(as scene: String) {
        model.stage(scene, .init(suggestions: [], error: "", emojiSearch: "", emojiSearchEmpty: "", voiceSeconds: 0,
                                 clipboardFavourites: [], clipboardRecent: [], clipboardEdit: "", voiceNote: "", voiceNoteSeconds: 0))
    }

    /// Its button, as wide as that is while it listens.
    private let button = UIBezierPath(roundedRect: CGRect(x: 393 - KeyboardTheme.sideMargin - MicButton.wide, y: KeyboardTheme.stripTop,
                                                          width: MicButton.wide, height: Design.Size.stripMic), cornerRadius: Design.Size.stripMic / 2)

    private struct Seen { var all = 0, inside = 0, dark = 0 }

    /// What is on the screen now: points of its colours, how many of them are in the button, and those as dark as its eyes.
    private func look() throws -> Seen {
        let scale = 3, width = Int(window.bounds.width) * scale, height = Int(window.bounds.height) * scale
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        UIGraphicsPushContext(context)
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        UIGraphicsPopContext()
        var seen = Seen()
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4, red = Int(bytes[i]), green = Int(bytes[i + 1])
                if red < 130, green < 60 { seen.dark += 1 }
                guard red > 200, red - green > 60 else { continue }
                seen.all += 1
                if button.contains(CGPoint(x: CGFloat(x) / CGFloat(scale), y: CGFloat(y) / CGFloat(scale))) { seen.inside += 1 }
            }
        }
        return seen
    }

    private func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    func testItSitsInTheButtonWhileItListens() async throws {
        try show()
        XCTAssertEqual(try look().all, 0)
        start()
        stage(as: "voice-listening")
        try await wait(1.6)
        XCTAssertTrue(model.showsMochi, "The mic makes room for it")
        let seen = try look()
        XCTAssertGreaterThan(seen.inside, 1500)
        XCTAssertGreaterThan(Double(seen.inside), 0.99 * Double(seen.all), "None of it is on the keys or cut off")
    }

    /// The phone is turned while it listens: the button goes to the new end of the bar, and Mochi with it.
    func testItGoesAlongWhenThePhoneIsTurned() async throws {
        try show()
        start()
        stage(as: "voice-listening")
        try await wait(1.6)
        for view in [stage.seat, stage!] { view.frame.size.width = 300 }
        try await wait(0.3)
        let sits = MochiSeat.place(in: 300)
        let mochi = try XCTUnwrap(stage.seat.layer.sublayers?.first)
        XCTAssertEqual(mochi.position.x, sits.x, accuracy: 0.5)
        XCTAssertEqual(mochi.position.y, sits.y, accuracy: 0.5)
        model.mic = .processing
        try await wait(0.3)
        XCTAssertEqual(try XCTUnwrap(drops.first).from.x, sits.x, accuracy: 0.5)
    }

    func testItSleepsUntilTheMicrophoneListens() async throws {
        try show()
        start()
        try await wait(1.6)
        let asleep = try look()
        XCTAssertGreaterThan(asleep.inside, 1500)
        model.mic = .recording(seconds: 0, level: 0, raw: false)
        // Not in the moment it blinks
        var awake = 0
        for _ in 0..<4 { try await wait(0.3); awake = max(awake, try look().dark) }
        XCTAssertGreaterThan(awake, asleep.dark + 30)
    }

    func testItDropsFromWhereItSits() async throws {
        try show()
        start()
        stage(as: "voice-listening")
        try await wait(1.6)
        model.mic = .processing
        try await wait(0.7)
        let drop = try XCTUnwrap(drops.first), sits = MochiSeat.place(in: 393)
        XCTAssertEqual(drop.from.x, sits.x, accuracy: 0.5)
        XCTAssertEqual(drop.from.y, sits.y, accuracy: 0.5)
        let seen = try look()
        XCTAssertGreaterThan(seen.all, 1500, "It is on the keys")
        XCTAssertEqual(seen.inside, 0)
        try await wait(1.5)
        XCTAssertEqual(try look().all, 0)
        XCTAssertFalse(model.showsMochi, "The mic is back")
        XCTAssertEqual(drops.count, 1)
    }

    func testCancelTakesItAway() async throws {
        try show()
        start()
        stage(as: "voice-listening")
        try await wait(1.6)
        stage(as: "keys-light")
        try await wait(0.4)
        XCTAssertEqual(try look().all, 0)
        XCTAssertFalse(model.showsMochi)
        XCTAssertTrue(drops.isEmpty, "Only what is done is dropped")
    }

    func testItKeepsStillWithReduceMotion() async throws {
        try show(isStill: true)
        start()
        stage(as: "voice-listening")
        try await wait(1.6)
        let seen = try look()
        XCTAssertGreaterThan(seen.inside, 1500)
        try await wait(0.5)
        XCTAssertEqual(try look().all, seen.all)
        model.mic = .processing
        try await wait(0.3)
        XCTAssertEqual(try look().all, 0)
        XCTAssertTrue(drops.isEmpty)
    }
}
