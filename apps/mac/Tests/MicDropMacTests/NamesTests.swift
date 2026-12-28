import DictationCore
import Foundation
import Testing
@testable import MicDropMac

@Suite(.serialized) struct NamesTests {
    private func temporary() -> NamesFile {
        NamesFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("words-\(UUID().uuidString).txt"))
    }

    /// What is typed on the card and what is edited by hand are the same list, and notes stay.
    @Test func theListIsTheFile() throws {
        let file = temporary()
        defer { try? FileManager.default.removeItem(at: file.url) }
        #expect(file.names.isEmpty)
        try file.add("Lumbini")
        #expect(try String(contentsOf: file.url, encoding: .utf8) == "Lumbini\n" && file.names == ["Lumbini"])

        try Data("# Names\r\n\r\nKeychron\r\n  Figma \r\n# Places\r\nBhaktapur\r\n\r\n".utf8).write(to: file.url)
        #expect(file.names == ["Keychron", "Figma", "Bhaktapur"])
        try file.add("Lumbini, #Mochi, FIGMA")
        #expect(try String(contentsOf: file.url, encoding: .utf8) == "# Names\n\nLumbini\nMochi\nKeychron\nFIGMA\n# Places\nBhaktapur\n")
        try file.delete("Keychron")
        try file.delete("Bhaktapur")
        #expect(try String(contentsOf: file.url, encoding: .utf8) == "# Names\n\nLumbini\nMochi\nFIGMA\n# Places\n")
        try file.add("  , ")
        #expect(file.names == ["Lumbini", "Mochi", "FIGMA"])
    }

    @Test func aFileThatCannotBeReadIsNotWrittenOver() throws {
        let file = temporary(), strange = Data([0xFF, 0xFE, 0xD8, 0x00])
        defer { try? FileManager.default.removeItem(at: file.url) }
        try strange.write(to: file.url)
        #expect(throws: (any Error).self) { try file.add("Lumbini") }
        #expect(throws: (any Error).self) { try file.delete("Lumbini") }
        #expect(try Data(contentsOf: file.url) == strange && file.names.isEmpty)
    }

    /// No room, or the file can't be written: what was typed stays in the box.
    @MainActor @Test func whatCouldNotBeAddedStaysInTheBox() throws {
        let file = temporary()
        defer { try? FileManager.default.removeItem(at: file.url) }
        try Data((0..<99).map { "Name \($0)\n" }.joined().utf8).write(to: file.url)
        #expect(try file.add("Lumbini, #Mochi") == "Mochi" && file.names.count == 100)
        #expect(try file.add("Mochi") == "Mochi")

        let model = CardModel()
        model.addNames = { _ in "Mochi" }
        model.newName = "Lumbini, Mochi"
        model.addName()
        #expect(model.newName == "Mochi")
    }

    /// What was typed isn't lost when the card closes. Esc drops it.
    @MainActor @Test func aNameInTheBoxIsKept() {
        let model = CardModel()
        var added: [String] = []
        model.addNames = { added.append($0); return "" }
        model.showsNames = true
        model.newName = "Lumbini"
        model.resetCard()
        #expect(added == ["Lumbini"] && model.newName.isEmpty && !model.showsNames)
        model.resetCard()
        #expect(added == ["Lumbini"])
    }

    /// After a tap: the speech model listens for them, and the clean-up knows them.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MICDROP_TEST_AUDIO"] != nil))
    func theyGoWithTheSoundAndTheCleanUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-names-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = HistoryStore(directory: folder), record = try history.begin(mimeType: Recorder.mimeType, rawMode: false)
        try history.appendAudio(try Data(contentsOf: URL(fileURLWithPath: ProcessInfo.processInfo.environment["MICDROP_TEST_AUDIO"]!)), to: record.id)
        let setup = URLSessionConfiguration.ephemeral
        setup.protocolClasses = [Listener.self]
        Listener.sent = []
        let pipeline = MacPipeline(client: OpenAIClient(secrets: SelfTest.FakeKey(), session: URLSession(configuration: setup)), history: history,
                                   commands: CommandClient(secrets: SelfTest.FakeKey()), words: ["Lumbini", "Mochi"]) { Material() }
        #expect(await pipeline.process(record.id) == .type("Lumbini is open."))
        let sent = Listener.sent
        #expect(sent.count == 2 && sent.first?.contains("name=\"keywords[]\"\r\n\r\nLumbini\r\n") == true)
        #expect(sent.last?.contains("often says these names") == true && sent.last?.contains("Lumbini, Mochi") == true)
        #expect(!MacPrompt.text().contains("often says these names"))
    }
}

/// Hears "lum beanie is open", and keeps what it was sent.
private final class Listener: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var sent: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var part = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&part, maxLength: part.count), count > 0 { body.append(contentsOf: part.prefix(count)) }
            stream.close()
        }
        Self.sent.append(String(decoding: body, as: UTF8.self))
        let isSound = request.url!.path.hasSuffix("/transcriptions")
        let answer = isSound ? #"{"text":"lum beanie is open"}"# : #"{"choices":[{"message":{"content":"Lumbini is open."},"finish_reason":"stop"}]}"#
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
