import DictationCore
import Foundation

/// Listens by itself, when that is turned on. After every pause what was said is handed on to be written, and it goes on listening. It
/// can also wait for a whistle, with the same microphone. Until someone talks nothing is kept, only the last moment is remembered: a
/// voice is noticed a little later than it begins.
@MainActor final class ByItself {
    struct Wish: Equatable {
        var words = false, whistle = false
        var isOn: Bool { words || whistle }
    }

    /// Whether it listens for words, and whether somebody is saying some.
    enum State { case off, quiet, talking }

    /// A sentence, and the box it was said for. It is in History, in a file that is still open.
    struct Said {
        let record: DictationRecord, box: UUID?
        var seconds = 0.0
    }

    private static let remembers = LiveSession.rate * 2 * 3 / 2 // a second and a half

    private(set) var state = State.off { didSet { if state != oldValue { onChange() } } }
    /// The microphone is on, for words or for a whistle.
    var isOpen: Bool { mic.isOpen }
    private(set) var wish = Wish()

    var onChange: () -> Void = {}
    var onLevel: (Float) -> Void = { _ in }
    /// To be written.
    var onSaid: (Said) -> Void = { _ in }
    var onWhistle: () -> Void = {}
    /// The microphone went away (`never`: it couldn't be opened), and in the middle of words (`cut`).
    var onEnd: (_ never: Bool, _ cut: Bool) -> Void = { _, _ in }
    /// Where the words go that begin now, and whether as they are said.
    var begins: () -> (box: UUID?, isRaw: Bool) = { (nil, false) }
    /// Longer than this, it is written without a pause.
    var longest = 120.0

    let mic: OpenMic
    private let history: HistoryStore
    private let makeEar: (@escaping @Sendable (Heard) -> Void) -> (Data) -> Void
    private var hear: ((Data) -> Void)?
    /// Goes up with every new ear: what an old one still tells is ignored.
    private var round = 0
    private var pauses = PauseFinder(), whistles = WhistleFinder()
    private var before = Data()
    private var said: Said?

    /// `makeEar`: what tells a voice from other sounds. Tests have a simple one.
    init(source: any SoundSource, history: HistoryStore,
         makeEar: @escaping (@escaping @Sendable (Heard) -> Void) -> (Data) -> Void = { let ear = SoundEar($0); return { ear.hear($0) } }) {
        mic = OpenMic(source: source)
        self.history = history
        self.makeEar = makeEar
        mic.onSound = { [weak self] in self?.take($0) }
        mic.onLevel = { [weak self] in self?.onLevel($0) }
        mic.onChange = { [weak self] in self?.micChanged() }
        mic.onEnd = { [weak self] in self?.micEnded(never: $0) }
    }

    /// How it should be from now on. What is being said is still written when words aren't wanted any more.
    func wish(_ new: Wish) {
        guard new != wish else { return }
        if !new.words { handOn() }
        if new.words, !wish.words { (pauses, before) = (PauseFinder(), Data()) }
        if new.whistle, !wish.whistle { whistles = WhistleFinder() }
        wish = new
        mic.isWanted = new.isOn
        showState()
    }

    /// Doesn't wait for the pause: what was said until now is written, and it goes on listening.
    func handOn() {
        guard said != nil else { return }
        pauses.end()
        write()
    }

    private func write() {
        guard let said else { return }
        self.said = nil
        before = Data()
        showState()
        onSaid(said)
    }

    /// Nothing stays of what is being said.
    func drop() {
        guard let said else { return }
        self.said = nil
        try? history.delete(id: said.record.id)
        pauses.end()
        before = Data()
        showState()
    }

    private func showState() { state = !mic.isOpen || !wish.words ? .off : said == nil ? .quiet : .talking }

    private func micChanged() {
        round += 1
        hear = nil
        if mic.isOpen {
            (pauses, whistles, before) = (PauseFinder(), WhistleFinder(), Data())
            let mine = round
            hear = makeEar { [weak self] heard in
                DispatchQueue.main.async { // in turn, which a task isn't
                    MainActor.assumeIsolated {
                        guard let self, mine == self.round else { return }
                        self.listen(to: heard)
                    }
                }
            }
        } else {
            handOn()
        }
        showState()
        onChange() // without words the state is the same
    }

    private func micEnded(never: Bool) {
        let cut = said != nil
        wish(Wish())
        onEnd(never, cut)
    }

    // MARK: - Sound

    private func take(_ sound: Data) {
        hear?(sound)
        guard wish.words else { return }
        if let said {
            try? history.appendAudio(sound, to: said.record.id)
            self.said?.seconds += Double(sound.count) / Double(LiveSession.rate * 2)
        } else {
            before = Data((before + sound).suffix(Self.remembers))
        }
    }

    private func listen(to heard: Heard) {
        if wish.words {
            switch pauses.hear(heard.speech, heard.level, at: heard.at) {
            case .voice: begin()
            case .pause: write()
            case .nothing: if let said, said.seconds > longest { handOn() }
            }
        }
        if wish.whistle, whistles.hear(heard.whistle, heard.level, at: heard.at) { onWhistle() }
    }

    private func begin() {
        guard said == nil else { return }
        let (box, isRaw) = begins()
        guard let record = try? history.begin(mimeType: SaidSound.mimeType, rawMode: isRaw) else { return pauses.end() }
        try? history.appendAudio(SaidSound.header + before, to: record.id)
        said = Said(record: record, box: box, seconds: Double(before.count) / Double(LiveSession.rate * 2))
        before = Data()
        showState()
    }
}
