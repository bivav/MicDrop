import AppKit
import DictationCore

WebCache.turnOff()
if let folder = ProcessInfo.processInfo.environment["MICDROP_BATCH"] {
    let key = MainActor.assumeIsolated { AppController.realKey }
    Task { await Batch.run(folder: URL(fileURLWithPath: folder), secrets: key); exit(0) }
    dispatchMain() // no "await" up here: it would keep the app's main queue from running
}
if let folder = ProcessInfo.processInfo.environment["MICDROP_LIVE"] {
    let key = MainActor.assumeIsolated { AppController.realKey }
    Task { await Batch.live(folder: URL(fileURLWithPath: folder), secrets: key); exit(0) }
    dispatchMain()
}
if let report = ProcessInfo.processInfo.environment["MICDROP_EAR"] { // ./selftest.sh mic
    Task {
        try? await Batch.ear().write(toFile: report, atomically: true, encoding: .utf8)
        exit(0)
    }
    dispatchMain()
}
if let report = ProcessInfo.processInfo.environment["MICDROP_LOOK"] { // ./selftest.sh look
    Task { @MainActor in
        try? await ScreenReader.describe().write(toFile: report, atomically: true, encoding: .utf8)
        exit(0)
    }
    dispatchMain()
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller: any NSApplicationDelegate = MainActor.assumeIsolated {
    if let pictures = DesignPictures() { return pictures as any NSApplicationDelegate }
    return AppController(test: TestSetup())
}
app.delegate = controller
app.run()
