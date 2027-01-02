#if DEBUG || MICDROP_TESTING
import DictationCore
import Foundation

/// For ./try-speech.sh: writes what each sound file (.m4a) or heard text (.txt) in a folder would be typed as, with the
/// saved key. For an order, name.selected or name.box next to it holds the text it is about. No window, no End key,
/// nothing typed. MICDROP_ENGLISH=on and MICDROP_SHORTEN=light, medium or strong try the settings, MICDROP_PHONE=on how
/// the iPhone's keyboard would carry out the orders, and MICDROP_HINTS="Mic drop,Mike" (or "") what is heard when the
/// speech model is told to listen for other words, or for none.
enum Batch {
    static func run(folder: URL, secrets: SecretStore) async {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["m4a", "txt"].contains($0.pathExtension) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let client = OpenAIClient(secrets: secrets)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-batch-\(UUID().uuidString)")
        let env = ProcessInfo.processInfo.environment
        let hints = env["MICDROP_HINTS"]?.split(separator: ",").map(String.init) ?? Trigger.hints
        let choices = Choices(english: env["MICDROP_ENGLISH"] == "on", shortening: env["MICDROP_SHORTEN"].flatMap(Shortening.init) ?? .off)
        let pipeline = MacPipeline(client: client, history: HistoryStore(directory: temp), commands: CommandClient(secrets: secrets),
                                   words: [], choices: choices, material: { Material() })
        defer { try? FileManager.default.removeItem(at: temp) }
        await withTaskGroup(of: (String, String).self) { group in
            for file in files {
                group.addTask {
                    do {
                        let raw = file.pathExtension == "txt" ? try String(contentsOf: file, encoding: .utf8)
                            : try await client.transcribe(audioFile: file, mimeType: "audio/mp4", names: hints)
                        if let call = Trigger.call(in: raw) {
                            let start = Date(), about = material(for: file), before = call.before.isEmpty ? "" : await pipeline.clean(call.before)
                            let place: String, text: String
                            if env["MICDROP_PHONE"] == "on" {
                                let result = try await client.carryOut(call.sentence, on: about.with(before), saidBefore: before, writesIn: choices.english ? .english : nil)
                                (place, text) = (result.place.rawValue, result.text)
                            } else {
                                let result = try await pipeline.carryOut(call.sentence, on: about, saidBefore: before)
                                (place, text) = (result.place.rawValue, result.place == .settings ? result.change.message : result.text)
                            }
                            let took = String(format: "%.1f s", Date().timeIntervalSince(start))
                            if place != "dictation" { return (file.lastPathComponent, "  heard: \(raw)\n  \(place) (\(took)): \(text)") }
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
    static func ear() async -> String {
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
