import Foundation

/// Finds where somebody begins to talk, and where they pause. `SpeechEar` tells what the sound is; how loud it is only tells
/// who talks from a television in the back.
struct PauseFinder {
    enum Moment { case nothing, voice, pause }

    /// Quiet for this long: what was said until then is written.
    static let pause: TimeInterval = 1
    /// Every answer is about the last half second, so the end of a word is heard in it for this much longer.
    static let echo: TimeInterval = 0.35
    /// How sure it has to be that this is speech: to begin, and in the middle of it. A room without a voice stays under 0.4.
    static let begins = 0.45, goesOn = 0.42
    /// This much louder than the room (dB). This far behind the one who talks, it is somebody else.
    static let above: Float = 6, stillAbove: Float = 4, behind: Float = 15

    private(set) var isTalking = false
    private var recent: [(at: TimeInterval, speech: Double, level: Float)] = []
    /// How loud the one who talks is. Remembered from one sentence to the next.
    private var voice: Float = -160
    private var lastSpeech: TimeInterval = 0, lastVoice: TimeInterval = 0, lastSoft: TimeInterval = 0
    /// What came before this was written already.
    private var from: TimeInterval = 0

    /// Nobody seems to talk, not even the beginning of a word.
    var isCalm: Bool {
        guard !isTalking, let softest = recent.map(\.level).min() else { return false }
        return recent.suffix(5).allSatisfy { $0.speech < Self.begins && $0.level < softest + Self.above }
    }

    /// Not waiting for the pause.
    mutating func end() { isTalking = false; from = (recent.last?.at ?? 0) + 0.5 }

    /// `speech`: from 0 to 1, for the last half second. `level`: how loud the newest part of it is, in dB; 0 is the loudest there is.
    mutating func hear(_ speech: Double, _ level: Float, at now: TimeInterval) -> Moment {
        let passed = Float(max(0, min(1, now - (recent.last?.at ?? now))))
        recent.append((now, speech, level))
        recent.removeAll { now - $0.at > 5 }
        // The softest moment of the last seconds. Nobody talks for that long without one
        let room = max(-70, recent.map(\.level).min() ?? level)
        let loudest = recent.filter { now - $0.at < 0.5 }.map(\.level).max() ?? level
        voice -= passed * (isTalking ? 1 : 0.2)
        let least = max(room + (isTalking ? Self.stillAbove : Self.above), voice - Self.behind)
        guard isTalking else {
            guard recent.suffix(3).filter({ $0.at > from && $0.speech >= Self.begins }).count > 1, loudest > least else { return .nothing }
            isTalking = true
            voice = max(voice, loudest)
            lastSpeech = now; lastVoice = now; lastSoft = now
            return .voice
        }
        voice = max(level, voice)
        if speech >= Self.goesOn, loudest > least { lastSpeech = now; lastVoice = max(lastVoice, now - Self.echo) }
        // The s at the end of "Thanks" doesn't sound like speech by itself
        if level > least, now - lastSpeech < 0.25 { lastVoice = now }
        if level <= least { lastSoft = now }
        let quiet = now - lastVoice
        // Something just became loud: the next answers tell whether it is the next word
        let mayGoOn = now - lastSoft > 0.05 && quiet < Self.pause + 0.4
        guard quiet >= Self.pause - 0.01, !mayGoOn else { return .nothing }
        isTalking = false
        return .pause
    }
}

/// Finds a whistle. It presses Return, and what is sent can't be taken back, so it has to be sure: a phone that rings isn't one.
struct WhistleFinder {
    /// Measured with somebody's real whistles, also soft ones and with a television on, and 150 ringtones, of which 6 pass.
    static let sure = 0.8, likely = 0.7
    static let above: Float = 6
    /// This often without one, and the next counts again. Every answer is about the last half second, so a tune is one whistle
    /// as long as its notes are closer together than that. Whoever whistles once more has waited longer.
    static let rest = 3

    private var recent: [(at: TimeInterval, whistle: Double, level: Float)] = []
    private var isOver = true
    private var without = 0
    private var from: TimeInterval = 0 // what came before this belongs to the last one

    /// `whistle`: from 0 to 1, for the last half second. True once for every whistle, about as soon as it is one.
    mutating func hear(_ whistle: Double, _ level: Float, at now: TimeInterval) -> Bool {
        recent.append((now, whistle, level))
        recent.removeAll { now - $0.at > 3 }
        without = whistle < 0.3 ? without + 1 : 0
        if !isOver, without >= Self.rest { isOver = true; from = now }
        let newest = recent.filter { now - $0.at < 0.45 }, room = recent.map(\.level).min() ?? level
        let whistles = newest.filter { $0.at > from }.map(\.whistle)
        guard isOver, whistles.filter({ $0 >= Self.likely }).count > 1, whistles.contains(where: { $0 >= Self.sure }),
              newest.map(\.level).max() ?? level > room + Self.above else { return false }
        isOver = false
        return true
    }
}
