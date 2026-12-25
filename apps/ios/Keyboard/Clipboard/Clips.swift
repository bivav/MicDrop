import DictationCore
import Foundation
import Observation
import UIKit

/// What the clipboard panel shows, and what is done with it. Looks at the iPhone's clipboard while the keyboard is open:
/// iOS tells a keyboard nothing about copies. Files and the clipboard are never read on the main thread.
@Observable @MainActor
final class Clips {
    /// One in the panel, with only the start of its text: a hundred of the longest would fill the keyboard's memory.
    struct Item: Hashable, Sendable {
        static let length = 200
        let id: UUID
        let start: String
        let isFavourite: Bool

        init(_ clip: Clip) {
            id = clip.id
            start = String(clip.text.drop(while: \.isWhitespace).prefix(Self.length))
            isFavourite = clip.isFavourite
        }
    }

    struct Shown: Equatable, Sendable {
        var favourites: [Item] = []
        var recent: [Item] = []

        init(_ list: ClipList = ClipList()) {
            favourites = list.favourites.map(Item.init)
            recent = list.recent.map(Item.init)
        }
    }

    /// Why copies aren't kept.
    enum Notice { case off, noFullAccess, notAllowed }

    private(set) var isOn = false
    /// Nil until it was read, and while the panel is closed.
    private(set) var shown: Shown?
    /// The bin was tapped, and the panel asks whether to clear.
    private(set) var asksToClear = false
    /// Any of these, or `notice`, may have changed.
    @ObservationIgnored var onChange: (() -> Void)?
    /// The panel is on the screen.
    @ObservationIgnored var isOpen = false {
        didSet {
            guard oldValue != isOpen else { return }
            shown = nil
            asksToClear = false
            if isOpen { reload() }
        }
    }

    @ObservationIgnored private let store: ClipboardStore?
    @ObservationIgnored private let clipboard: any PhoneClipboard
    @ObservationIgnored private let reader: CopyReader
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var hasFullAccess = false
    @ObservationIgnored private var watching: Task<Void, Never>?
    #if PICTURES
    @ObservationIgnored private var staged: Shown?

    /// The last of each is the oldest.
    func stage(isOn: Bool, favourites: [String], recent: [String]) {
        closed()
        hasFullAccess = true
        self.isOn = isOn
        var list = ClipList(), now = Date()
        for text in (favourites + recent).reversed() {
            now += 1
            list.add(text, now: now)
            if favourites.contains(text), let id = list.clips.last?.id { list.setFavourite(id, true, now: now) }
        }
        staged = Shown(list)
    }
    #endif

    /// One change after the other, so that the panel ends with the last.
    private static let files = DispatchQueue(label: "com.bivav.dictation.clips", qos: .userInitiated)

    init(store: ClipboardStore? = .shared(), clipboard: any PhoneClipboard = SystemClipboard(), reader: CopyReader = .shared,
         defaults: UserDefaults = .appGroup ?? .standard) {
        self.store = store
        self.clipboard = clipboard
        self.reader = reader
        self.defaults = defaults
    }

    var notice: Notice? {
        if !hasFullAccess { return .noFullAccess }
        if !isOn { return .off }
        return reader.wasRefused ? .notAllowed : nil
    }

    // MARK: - Keeping copies

    func opened(hasFullAccess: Bool) {
        self.hasFullAccess = hasFullAccess
        isOn = AppSettings.load(from: defaults).keepsClipboard
        watch()
    }

    func closed() {
        watching?.cancel()
        watching = nil
    }

    /// From the panel. Keeps what is on the clipboard now, too.
    func turnOn() {
        guard hasFullAccess else { return }
        var settings = AppSettings.load(from: defaults)
        settings.keepsClipboard = true
        settings.save(to: defaults)
        isOn = true
        onChange?()
        watch()
    }

    private func watch() {
        closed()
        guard isOn, hasFullAccess, let store else { return }
        watching = Task { [weak self, clipboard, reader] in
            while !Task.isCancelled {
                let look = await Self.look(at: clipboard, reader, store)
                guard let self else { return } // the keyboard is gone
                if look != .nothingNew { self.reload() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Not on Swift's own threads, of which there are few: iOS may be asking the user meanwhile.
    private nonisolated static func look(at clipboard: any PhoneClipboard, _ reader: CopyReader, _ store: ClipboardStore) async -> CopyReader.Look {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async { done.resume(returning: reader.look(at: clipboard, keepingIn: store)) }
        }
    }

    // MARK: - Panel

    /// The whole text, after every change made so far.
    func text(of id: UUID) -> String? {
        guard let store else { return nil }
        return Self.files.sync { store.list() }.clips.first { $0.id == id }?.text
    }

    func setFavourite(_ id: UUID, _ on: Bool) { change { $0.setFavourite(id, on, now: Date()) } }
    func delete(_ id: UUID) { change { $0.delete(id) } }
    func edit(_ id: UUID, to text: String) { change { $0.edit(id, to: text) } }

    var canClear: Bool { shown?.recent.isEmpty == false }

    func askToClear() {
        guard canClear else { return }
        asksToClear = true
        onChange?()
    }

    func cancelClearing() {
        asksToClear = false
        onChange?()
    }

    /// All but the favourites.
    func clear() {
        asksToClear = false
        change { $0.clear() }
    }

    private func change(_ change: @escaping @Sendable (inout ClipList) -> Void) {
        guard let store else { return }
        Self.files.async { try? store.change(change) } // when the disk is full it stays as it was
        reload()
    }

    private func reload() {
        guard isOpen else { return }
        #if PICTURES
        if let staged {
            shown = staged
            onChange?()
            return
        }
        #endif
        let store = store
        Self.files.async { [weak self] in
            let shown = Shown(store?.list() ?? ClipList())
            Task { @MainActor in
                guard let self, self.isOpen else { return }
                self.shown = shown
                self.onChange?()
            }
        }
    }
}

struct SystemClipboard: PhoneClipboard {
    var changeCount: Int { UIPasteboard.general.changeCount }
    var hasStrings: Bool { UIPasteboard.general.hasStrings }
    func text() -> String? { UIPasteboard.general.string }
}
