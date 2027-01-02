import Foundation

/// Waits for a whistle while the cursor is in a text box, when that is turned on. It only listens: nothing is recorded or sent.
@MainActor
final class Whistler {
    var onWhistle: () -> Void = {}
    private(set) var isOn = false
    private let ear: any Listening
    private var finder = WhistleFinder()

    init(ear: any Listening) { self.ear = ear }

    func turn(on: Bool) {
        guard on != isOn else { return }
        isOn = on
        guard on else { ear.stop(.whistle); return }
        finder = WhistleFinder()
        ear.listen(for: .whistle) { [weak self] heard in
            guard let self, self.isOn, self.finder.hear(heard.whistle, heard.level, at: heard.at) else { return }
            self.onWhistle()
        }
    }
}
