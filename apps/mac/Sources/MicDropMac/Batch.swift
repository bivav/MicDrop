#if DEBUG || MICDROP_TESTING
import DictationCore
import Foundation

/// For ./try-speech.sh: writes what each sound file (.m4a) or heard text (.txt) in a folder would be typed as, with the
/// saved key. For an order, name.selected or name.box next to it holds the text it is about. No window, no End key,
/// nothing typed. MICDROP_ENGLISH=on and MICDROP_SHORTEN=light, medium or strong try the settings.
enum Batch {
    static func run(folder: URL, secrets: SecretStore) async {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["m4a", "txt"].contains($0.pathExtension) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let client = OpenAIClient(secrets: secrets)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-batch-\(UUID().uuidString)")
        let env = ProcessInfo.processInfo.environment
        let choices = Choices(english: env["MICDROP_ENGLISH"] == "on", shortening: env["MICDROP_SHORTEN"].flatMap(Shortening.init) ?? .off)
        let pipeline = MacPipeline(client: client, history: HistoryStore(directory: temp), commands: CommandClient(secrets: secrets),
                                   words: [], choices: choices, material: { Material() })
        defer { try? FileManager.default.removeItem(at: temp) }
        await withTaskGroup(of: (String, String).self) { group in
            for file in files {
                group.addTask {
                    do {
                        let raw = file.pathExtension == "txt" ? try String(contentsOf: file, encoding: .utf8)
                            : try await client.transcribe(audioFile: file, mimeType: "audio/mp4")
                        if Trigger.command(in: raw) != nil {
                            let start = Date()
                            let result = try await pipeline.carryOut(raw, on: material(for: file))
                            let took = String(format: "%.1f s", Date().timeIntervalSince(start))
                            if result.place != .dictation { return (file.lastPathComponent, "  heard: \(raw)\n  \(result.place.rawValue) (\(took)): \(result.place == .settings ? result.change.message : result.text)") }
                        }
                        return (file.lastPathComponent, "  heard: \(raw)\n  typed: \(await pipeline.clean(raw))")
                    } catch { return (file.lastPathComponent, "  FAILED: \((error as? DictationError)?.macText ?? "\(error)")") }
                }
            }
            var results: [(String, String)] = []
            for await result in group { results.append(result) }
            for (name, text) in results.sorted(by: { $0.0 < $1.0 }) { print("\(name)\n\(text)") }
        }
    }

    /// ./try-speech.sh <folder> live: what is typed while the key is held, with the second at which each piece came.
    static func live(folder: URL, secrets: SecretStore) async {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "m4a" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        await withTaskGroup(of: (String, String).self) { group in
            for file in files {
                group.addTask { @MainActor in
                    let length = Double(LiveEar.sound(of: file)?.count ?? 0) / 2 / LiveWords.rate
                    let live = LiveWords(secrets: secrets, testAudio: file), start = Date(), log = Log()
                    var text = LiveText()
                    func add(_ more: String) { if !more.isEmpty { log.add(String(format: "  %5.1f s  ", Date().timeIntervalSince(start)) + more) } }
                    live.onText = { if Trigger.beginning(of: $0, whole: false) == .words { add(text.next($0, .talking)) } }
                    live.onProblem = { log.add("  PROBLEM: \($0)") }
                    live.prepare()
                    try? await Task.sleep(for: .seconds(0.4)) // as when a key is held
                    live.send()
                    try? await Task.sleep(for: .seconds(max(0, length - 0.4)))
                    let last = await live.finish()
                    if Trigger.beginning(of: last.text, whole: true) == .order { log.add("  an order, not typed: \(LiveWords.shown(last.text))") } else { add(text.next(last.text, .end)) }
                    log.add(String(format: "  all there %.1f s after the key was let go%@: ", Date().timeIntervalSince(start) - length, last.isWhole ? "" : " (NOT WHOLE)") + text.typed)
                    return (file.lastPathComponent, String(format: "  %.1f s of speech\n", length) + log.lines.joined(separator: "\n"))
                }
            }
            var results: [(String, String)] = []
            for await result in group { results.append(result) }
            for (name, text) in results.sorted(by: { $0.0 < $1.0 }) { print("\(name)\n\(text)") }
        }
    }

    /// ./selftest.sh mic: whether the recording and the live sound can use the real microphone together, and how fast each
    /// starts. Only counts what comes in; the sound is thrown away at once and goes nowhere.
    @MainActor static func ear() async -> String {
        var lines: [String] = []
        for together in [false, true, true] {
            let recorder = Recorder(), ear = LiveEar(), log = Log(), start = Date()
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-\(UUID().uuidString).aac")
            let ready: Double = await withCheckedContinuation { done in
                recorder.start(into: file) { ok in done.resume(returning: ok ? Date().timeIntervalSince(start) : -1) }
                if together { ear.start { log.add("\(Date().timeIntervalSince(start)) \($0.count) \($0.contains { $0 != 0 } ? 1 : 0)") } }
            }
            try? await Task.sleep(for: .seconds(1.5))
            ear.stop()
            let took = Date().timeIntervalSince(start)
            let clip: Clip? = await withCheckedContinuation { done in recorder.stop { done.resume(returning: $0) } }
            try? FileManager.default.removeItem(at: file)
            let pieces = log.lines.map { $0.split(separator: " ").compactMap { Double($0) } }, bytes = pieces.reduce(0) { $0 + $1[1] }
            lines.append(String(format: "recording ready after %.2f s, %.2f s recorded", ready, clip?.seconds ?? -1)
                + (together ? String(format: "; live sound from %.2f s, %.2f s of it in %.2f s, not silent: ", pieces.first?[0] ?? -1, bytes / 2 / LiveWords.rate, took) + "\(pieces.contains { $0[2] == 1 })" : " (alone)"))
            try? await Task.sleep(for: .seconds(0.3))
        }
        // Listening by itself goes on in the next file at every pause
        let recorder = Recorder(), ear = SpeechEar(), files = (0..<3).map { _ in FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-\(UUID().uuidString).aac") }
        let sounds = Log(), start = Date(), finder = Log()
        var pauses = PauseFinder(), whistles = WhistleFinder(), first: Double?
        func seen(_ what: String) { finder.add(what + String(format: " at %.1f s", Date().timeIntervalSince(start))) }
        ear.listen(for: .words) { heard in
            if first == nil { first = Date().timeIntervalSince(start) }
            sounds.add("\(heard.level) \(heard.speech) \(heard.whistle)")
            let moment = pauses.hear(heard.speech, heard.level, at: heard.at)
            if moment != .nothing { seen("\(moment)") }
            if whistles.hear(heard.whistle, heard.level, at: heard.at) { seen("whistle") }
        }
        _ = await withCheckedContinuation { done in recorder.start(into: files[0]) { done.resume(returning: $0) } }
        var seconds: [Double] = []
        for file in files.dropFirst() {
            try? await Task.sleep(for: .seconds(4))
            let turned = Date()
            let (clip, ok) = await withCheckedContinuation { done in recorder.turn(into: file) { done.resume(returning: ($0, $1)) } }
            seconds.append(clip?.seconds ?? -1)
            lines.append(String(format: "went on in the next file after %.2f s: \(ok), %.2f s recorded", Date().timeIntervalSince(turned), clip?.seconds ?? -1))
        }
        try? await Task.sleep(for: .seconds(1.5))
        let last: Clip? = await withCheckedContinuation { done in recorder.stop { done.resume(returning: $0) } }
        seconds.append(last?.seconds ?? -1)
        lines.append(String(format: "three files: %.2f s recorded in %.2f s", seconds.reduce(0, +), Date().timeIntervalSince(start)))
        ear.stop(.words)
        let heard = sounds.lines.map { $0.split(separator: " ").compactMap { Double($0) } }
        lines.append(String(format: "what the sound is, first told after %.2f s, %d times", first ?? -1, heard.count))
        func shown(_ place: Int, _ scale: Double) -> String { heard.map { "\(Int($0[place] * scale))" }.joined(separator: " ") }
        lines += ["ten times a second, dB: " + shown(0, 1), "speech, of 100: " + shown(1, 100), "whistle, of 100: " + shown(2, 100)]
        lines.append("noticed: " + (finder.lines.isEmpty ? "nothing" : finder.lines.joined(separator: ", ")))
        for file in files { try? FileManager.default.removeItem(at: file) }
        return lines.joined(separator: "\n")
    }

    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        var lines: [String] { lock.withLock { all } }
        func add(_ line: String) { lock.withLock { all.append(line) } }
    }

    private static func material(for file: URL) -> Material {
        for (kind, name) in [(Material.Kind.selection, "selected"), (.box, "box")] {
            if let text = try? String(contentsOf: file.deletingPathExtension().appendingPathExtension(name), encoding: .utf8) {
                return Material(kind: kind, text: text, editable: .yes)
            }
        }
        return Material()
    }
}
#endif
