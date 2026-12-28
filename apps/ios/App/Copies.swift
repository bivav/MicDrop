import DictationCore
import Foundation
import Observation

/// What the keyboard kept of what was copied, for the app.
@Observable @MainActor
final class Copies {
    private(set) var favourites: [Clip] = []
    private(set) var recent: [Clip] = []
    private(set) var isOn = false
    /// iOS asks about every copy or gives none, so nothing is kept.
    private(set) var isAsked = false

    @ObservationIgnored private let store: ClipboardStore?
    @ObservationIgnored private let clipboard: any PhoneClipboard
    @ObservationIgnored private let reader: CopyReader
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let access: PasteAccess

    init(store: ClipboardStore? = .shared(), clipboard: any PhoneClipboard = SystemClipboard(), reader: CopyReader = .shared,
         defaults: UserDefaults = .appGroup ?? .standard) {
        self.store = store
        self.clipboard = clipboard
        self.reader = reader
        self.defaults = defaults
        access = PasteAccess(defaults: defaults)
        reload()
    }

    var isEmpty: Bool { favourites.isEmpty && recent.isEmpty }
    /// Also when only a damaged file is left: it may hold copies.
    private(set) var canClear = false

    /// The keyboard changes all of it while the app is open.
    func reload() {
        let list = store?.list() ?? ClipList()
        if favourites != list.favourites { favourites = list.favourites }
        if recent != list.recent { recent = list.recent }
        canClear = store?.canClear() == true
        isOn = AppSettings.load(from: defaults).keepsClipboard
        isAsked = isOn && access.keepsNothing
    }

    /// Keeps the last copy, if iOS lets it. Its question can take long, so not on the main thread. `isOpening`: the user opened the
    /// Clipboard page, or came back to it.
    func look(isOpening: Bool = false) async {
        reload()
        guard isOn, let store else { return }
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { [clipboard, reader, access] in
                _ = reader.look(at: clipboard, keepingIn: store, access: access, isOpening: isOpening)
                done.resume()
            }
        }
        reload()
    }

    /// The app is back. Only after a visit to the settings it looks on its own: the Clipboard page does when it is open.
    func becameActive() {
        reload()
        if access.wasInSettings { Task { await look() } }
    }

    func turn(on: Bool) {
        var settings = AppSettings.load(from: defaults)
        settings.keepsClipboard = on
        settings.save(to: defaults)
        if on { access.startOver() }
        reload()
        if on { Task { await look() } }
    }

    func goesToSettings() { access.openedSettings() }

    func setFavourite(_ clip: Clip, _ on: Bool) { change { $0.setFavourite(clip.id, on, now: Date()) } }
    func delete(_ clip: Clip) { change { $0.delete(clip.id) } }
    /// All but the favourites.
    func clear() {
        try? store?.clear()
        reload()
    }

    private func change(_ change: (inout ClipList) -> Void) {
        try? store?.change(change) // when the disk is full it stays as it was
        reload()
    }
}
