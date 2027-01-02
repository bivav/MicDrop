import DictationCore
import Foundation
import Testing
@testable import MicDropMac

struct MaterialTests {
    /// What was said before an order goes where a dictation would have put it.
    @Test func wordsBeforeAnOrder() {
        let box = Material(kind: .box, text: "Hi Ram. Bye", cursor: 7)
        #expect(box.with("It left today.") == "Hi Ram. It left today. Bye" && box.with("") == "Hi Ram. Bye")
        #expect(Material(kind: .box, text: "Hi Ram.").with("Bye") == "Hi Ram. Bye")
        #expect(Material(kind: .box, text: "🙂 ok", cursor: 99).with("Bye") == "🙂 ok Bye")
        #expect(Material(kind: .selection, text: "old").with("new") == "new" && Material().with("new") == "new")
    }

    /// Bullets, mentions and emojis can be pictures in what an app tells, and other apps count spaces differently.
    @Test func theSameText() {
        #expect("one\n two".isSame(as: "one two") && "• milk\n• eggs 🥚".isSame(as: "milk\neggs"))
        #expect(!"milk".isSame(as: "eggs") && !"🙂".isSame(as: "👍") && !"".isSame(as: "milk"))
    }
}

/// Orders against tools/pretend_openai.py, which answers with the text in capitals.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MICDROP_TEST_SERVER"] != nil))
struct SpokenOrderTests {
    private let server = URL(string: ProcessInfo.processInfo.environment["MICDROP_TEST_SERVER"] ?? "http://127.0.0.1:9/v1")!

    private func say(_ heard: String, on about: Material = Material(editable: .yes), isTyped: Bool = false, isCalled: Bool = false,
                     harder: @escaping @MainActor @Sendable () async -> Material? = { nil }) async throws -> MacOutcome {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = HistoryStore(directory: folder), record = try history.begin(mimeType: Recorder.mimeType, rawMode: false)
        let pipeline = MacPipeline(client: OpenAIClient(secrets: SelfTest.FakeKey(), baseURL: server), history: history,
                                   commands: CommandClient(secrets: SelfTest.FakeKey(), baseURL: server), words: [], material: { about }, harder: harder)
        return await pipeline.process(record.id, heard: heard, isTyped: isTyped, isCalled: isCalled)
    }
    private func text(_ outcome: MacOutcome) -> String? { if case .did(let result, _, _) = outcome { result.text } else { nil } }

    @Test func inAnEmptyBox() async throws {
        #expect(try await say("Mic drop, write a good message") == .did(CommandResult(place: .replace, text: "[NEW TEXT]"), on: Material(editable: .yes), saidBefore: ""))
    }

    /// The words before it are written as a dictation, and are part of the text the order is about.
    @Test func inTheMiddleOfTalking() async throws {
        let box = Material(kind: .box, text: "Hi Ram.", editable: .yes)
        #expect(try await say("um so let's meet on Tuesday, no, Wednesday at six. Mic drop, make it loud", on: box)
            == .did(CommandResult(place: .replace, text: "[HI RAM. LET'S MEET ON WEDNESDAY AT 6.]"), on: box, saidBefore: "Let's meet on Wednesday at 6."))
    }

    /// While the key was held the words were typed already, so they are in the box.
    @Test func afterWordsThatWereTyped() async throws {
        let box = Material(kind: .box, text: "Hi Ram. See you at six.", editable: .yes)
        #expect(try await say("See you at six. Mic drop, make it loud", on: box, isTyped: true)
            == .did(CommandResult(place: .replace, text: "[HI RAM. SEE YOU AT SIX.]"), on: box, saidBefore: ""))
        #expect(try await say("See you at six. Mic drop, that we talked about", on: box, isTyped: true) == .type("Mic drop, that we talked about"))
        #expect(try await say("See you at six. Mic drop, that we talked about", on: box) == .type("Let's meet on Wednesday at 6."))
    }

    /// "Mic drop", a pause, and then the order.
    @Test func theOrderComesNext() async throws {
        let box = Material(kind: .box, text: "one", editable: .yes)
        #expect(try await say("Mic drop", on: box) == .called)
        #expect(try await say("He won the debate, mic drop.", on: box) == .type("Let's meet on Wednesday at 6."), "It asks for nothing, so all of it is typed")
        #expect(try await text(say("make it loud", on: box, isCalled: true)) == "[ONE]")
    }

    /// Some apps don't say what is in a box. It is only copied when the order needs it.
    @Test func anAppThatSaysNothing() async throws {
        let copied = Material(kind: .selection, text: "one two")
        #expect(try await say("Mic drop, make it shorter", on: Material(), harder: { copied })
            == .did(CommandResult(place: .replace, text: "[ONE TWO]"), on: copied, saidBefore: ""))
        #expect(try await say("Mic drop, make it shorter", on: Material()) == .did(CommandResult(place: .noText, text: ""), on: Material(), saidBefore: ""))
        #expect(try await text(say("Mic drop, write a message", on: Material(), harder: { Issue.record("copied for nothing"); return nil })) == "[NEW TEXT]")
        let password = Material(refusal: "Not here")
        #expect(try await say("Mic drop, make it shorter", on: password, harder: { copied }) == .did(CommandResult(place: .cannot, text: "Not here"), on: password, saidBefore: ""))
    }
}
