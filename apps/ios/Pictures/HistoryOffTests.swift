import DictationCore
import UIKit
import XCTest

/// With History off, a dictation is deleted once it is typed.
@MainActor
final class HistoryOffTests: XCTestCase {
    private var folder: URL!
    private var store: HistoryStore!
    private var model: KeyboardModel!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        store = HistoryStore(directory: folder)
        model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: store)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    func testNothingOfADictationIsKept() throws {
        let typed = try store.begin(mimeType: "audio/mp4", rawMode: false), earlier = try store.begin(mimeType: "audio/mp4", rawMode: false)
        try store.appendAudio(Data(repeating: 1, count: 4_000), to: typed.id)
        var settings = AppSettings()
        model.forget(typed.id, settings)
        XCTAssertEqual(store.all().count, 2, "On, it stays")

        settings.keepsHistory = false
        model.forget(typed.id, settings)
        XCTAssertEqual(store.all().map(\.id), [earlier.id], "Only what was just typed goes")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.audioURL(for: typed.id).path), "Its sound too")
    }
}
