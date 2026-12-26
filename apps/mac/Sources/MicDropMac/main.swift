import AppKit
import DictationCore

WebCache.turnOff()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
// The ways in for the scripts next to this package are only in the build they make for themselves (./build.sh --testing).
#if DEBUG || MICDROP_TESTING
/// Does one thing without the app, and quits. No "await" up here: it would keep the app's main queue from running.
func only(_ name: String, _ work: @escaping @MainActor (String) async -> Void) {
    guard let value = ProcessInfo.processInfo.environment[name] else { return }
    Task { await work(value); exit(0) }
    dispatchMain()
}
only("MICDROP_BATCH") { await Batch.run(folder: URL(fileURLWithPath: $0), secrets: AppController.realKey) } // ./try-speech.sh
only("MICDROP_LIVE") { await Batch.live(folder: URL(fileURLWithPath: $0), secrets: AppController.realKey) }
only("MICDROP_EAR") { try? await Batch.ear().write(toFile: $0, atomically: true, encoding: .utf8) } // ./selftest.sh mic
only("MICDROP_LOOK") { try? await ScreenReader.describe().write(toFile: $0, atomically: true, encoding: .utf8) } // ./selftest.sh look
let controller: any NSApplicationDelegate = MainActor.assumeIsolated {
    if let pictures = DesignPictures() { return pictures as any NSApplicationDelegate }
    if let keys = KeyProbe() { return keys as any NSApplicationDelegate }
    return AppController(test: SelfTest()?.setup)
}
#else
let controller = MainActor.assumeIsolated { AppController(test: nil) }
#endif
app.delegate = controller
app.run()
