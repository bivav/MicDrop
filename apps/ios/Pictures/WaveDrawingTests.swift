import DictationCore
import UIKit
import XCTest

/// The wave on the screen, moved by `MochiStage`. A `TimelineView` moved it in the simulator but not on a real iPhone, so only an
/// iPhone shows whether that is right.
@MainActor
final class WaveDrawingTests: XCTestCase {
    private var window: UIWindow!
    private var model: KeyboardModel!
    private var stage: MochiStage!

    private func show(isStill: Bool) throws {
        model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        stage = MochiStage(model: model, isStill: { isStill })
        window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.windowLevel = .alert
        window.frame = CGRect(x: 0, y: 0, width: 393, height: KeyboardTheme.totalHeight)
        window.overrideUserInterfaceStyle = .light
        let root = UIViewController()
        root.view.backgroundColor = .white
        window.rootViewController = root
        window.isHidden = false
        stage.frame = window.bounds
        stage.wave.frame.origin = CGPoint(x: 20, y: 20)
        root.view.addSubview(stage.wave)
        root.view.addSubview(stage)
    }

    override func tearDown() async throws { window?.isHidden = true }

    private func listen(loud: Bool) async throws {
        if loud {
            model.stage("voice-listening", .init(suggestions: [], error: "", emojiSearch: "", emojiSearchEmpty: "", voiceSeconds: 0,
                                                 clipboardFavourites: [], clipboardRecent: [], clipboardEdit: "", voiceNote: "", voiceNoteSeconds: 0))
        } else { model.mic = .recording(seconds: 0, level: 0, raw: false) }
        try await Task.sleep(for: .seconds(0.9))
    }

    /// The rows of the wave with pink in them, as they are on the screen now: nothing is drawn for this.
    private func height() throws -> Int {
        let size = SilkWaveView.size, width = Int(size.width), rows = Int(size.height), place = stage.wave.frame
        var bytes = [UInt8](repeating: 0, count: width * rows * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: rows, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        window.drawHierarchy(in: window.bounds.offsetBy(dx: -place.minX, dy: -place.minY), afterScreenUpdates: false)
        UIGraphicsPopContext()
        return (0..<rows).filter { y in (0..<width).contains { Int(bytes[(y * width + $0) * 4]) - Int(bytes[(y * width + $0) * 4 + 1]) > 25 } }.count
    }

    func testItFollowsTheVoice() async throws {
        try show(isStill: false)
        XCTAssertEqual(try height(), 0)
        try await listen(loud: false)
        let quiet = try height()
        XCTAssertGreaterThan(quiet, 0, "It lies there while nobody speaks")
        XCTAssertLessThan(quiet, 7)
        try await listen(loud: true)
        XCTAssertGreaterThan(try height(), quiet + 6)
    }

    func testItGoesWhenTheDictationEnds() async throws {
        try show(isStill: false)
        try await listen(loud: true)
        model.mic = .idle
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(try height(), 0)
        try await listen(loud: false)
        XCTAssertGreaterThan(try height(), 0, "It comes back for the next one")
    }

    /// With Reduce Motion it doesn't move, but it is there.
    func testItIsThereWithoutMovement() async throws {
        try show(isStill: true)
        try await listen(loud: false)
        XCTAssertGreaterThan(try height(), 6)
    }
}
