import DictationCore
import Foundation

/// Where sound comes from: the keyboard's recorder, or a pretend one in tests.
@MainActor protocol SoundSource: AnyObject {
    /// Throws when there is no microphone. `clean`: as iOS makes it, without echo and noise. `gone`: somebody else has it now.
    func open(clean: Bool, sound: @escaping (Data) -> Void, level: @escaping (Float) -> Void, gone: @escaping () -> Void) async throws
    func close() async
}

extension WebAudioRecorder: SoundSource {
    func open(clean: Bool, sound: @escaping (Data) -> Void, level: @escaping (Float) -> Void, gone: @escaping () -> Void) async throws {
        (onSound, onLevel, onFailure) = (sound, level, gone)
        try await listen(clean: clean)
    }

    func close() async {
        (onSound, onLevel, onFailure) = (nil, nil, nil)
        _ = try? await stop()
    }
}

/// The microphone, for as long as it is wanted. Nobody opens or closes it: it is only told whether it is wanted, as often as anybody
/// likes, and one task brings it there, a step at a time. So fast changes can't overtake each other, and as every step has a time limit,
/// none can leave it open or keep it closed.
@MainActor final class OpenMic {
    /// How long the last one may take to close. How long it takes to open, `WebAudioRecorder` limits.
    private static let closes: Duration = .seconds(3)
    /// Without any sound for this long, it is opened again, and after a few times given up.
    var silence = Duration.seconds(3)
    private static let mostTries = 3
    /// iOS makes a new keyboard for each box, while the old one still lets go of the microphone.
    private static var closing: Task<Void, Never>?

    var isWanted = false { didSet { if isWanted != oldValue { go() } } }
    private(set) var isOpen = false { didSet { if isOpen != oldValue { onChange() } } }

    var onChange: () -> Void = {}
    var onSound: (Data) -> Void = { _ in }
    var onLevel: (Float) -> Void = { _ in }
    /// It isn't wanted any more: it couldn't be opened (true), or somebody else has it.
    var onEnd: (_ never: Bool) -> Void = { _ in }
    /// What has to be over before it opens.
    var waits: () async -> Void = {}

    private let source: any SoundSource
    private var work: Task<Void, Never>?
    /// From before it opens until it has closed.
    private var holds = false
    private var heardAt = ContinuousClock.now
    private var tries = 0, opensAgain = false

    init(source: any SoundSource) { self.source = source }

    /// Until somebody else can have the recorder. It has to be unwanted by then.
    func released() async {
        while holds { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func go() {
        guard work == nil else { return }
        work = Task {
            while isWanted != isOpen || opensAgain {
                if isOpen { await close() } else if isWanted { await open() } else { opensAgain = false }
            }
            work = nil // nothing waits between the last look and this
        }
    }

    private func open() async {
        opensAgain = false
        if let other = Self.closing { _ = await Deadline.wait(for: other, timeout: Self.closes) }
        await waits()
        guard isWanted else { return }
        holds = true
        do {
            // A whistle is noise to iOS. Where nothing comes without its cleaning, it is better than nothing
            try await source.open(clean: tries % 2 == 1, sound: { [weak self] in self?.heard($0) }, level: { [weak self] in self?.onLevel($0) },
                                  gone: { [weak self] in self?.end(never: false) })
            heardAt = .now
            isOpen = true
        } catch {
            await close()
            end(never: true)
        }
    }

    private func close() async {
        isOpen = false
        let close = Task { await source.close() }
        Self.closing = close
        _ = await Deadline.wait(for: close, timeout: Self.closes)
        holds = false
    }

    private func end(never: Bool) {
        guard isWanted else { return }
        isWanted = false
        tries = 0
        onEnd(never)
    }

    private func heard(_ sound: Data) {
        guard isOpen, isWanted else { return }
        if sound.contains(where: { $0 != 0 }) { (heardAt, tries) = (.now, 0) } // a microphone always hears a little
        onSound(sound)
    }

    /// Now and then: whether sound still comes.
    func check() {
        guard isOpen, isWanted, !opensAgain, .now - heardAt > silence else { return }
        tries += 1
        guard tries < Self.mostTries else { return end(never: true) }
        opensAgain = true
        go()
    }
}
