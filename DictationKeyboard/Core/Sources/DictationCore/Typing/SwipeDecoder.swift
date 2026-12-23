import Foundation

/// Where the letters are, in key widths (centre to centre), so the same numbers fit any keyboard size.
public struct SwipeLayout: Sendable {
    /// a…z.
    public let centers: [SIMD2<Float>]

    public init(centers: [SIMD2<Float>]) {
        precondition(centers.count == 26)
        self.centers = centers
    }

    /// QWERTY with the usual offsets; `rowHeight` in key widths.
    public static func qwerty(rowHeight: Float) -> SwipeLayout {
        var centers = [SIMD2<Float>](repeating: .zero, count: 26)
        for (row, (letters, inset)) in [("qwertyuiop", Float(0.5)), ("asdfghjkl", 1), ("zxcvbnm", 2)].enumerated() {
            for (column, letter) in letters.utf8.enumerated() {
                centers[Int(letter) - 97] = SIMD2(inset + Float(column), (Float(row) + 0.5) * rowHeight)
            }
        }
        return SwipeLayout(centers: centers)
    }

    /// Straight lines from letter to letter, as `SwipeDecoder.points` points at equal steps.
    fileprivate func idealPath(_ letters: [Int], count: Int, length: Float, into out: inout [SIMD2<Float>]) {
        let step = length / Float(SwipeDecoder.points - 1)
        var i = 0
        var walked: Float = 0
        for leg in 1..<count {
            let a = centers[letters[leg - 1]], b = centers[letters[leg]]
            let piece = SwipeDecoder.length(b - a)
            while i < SwipeDecoder.points - 1, Float(i) * step <= walked + piece {
                out[i] = a + (b - a) * ((Float(i) * step - walked) / piece)
                i += 1
            }
            walked += piece
        }
        while i < SwipeDecoder.points { out[i] = centers[letters[count - 1]]; i += 1 }
    }
}

/// Turns the path of a finger into words: compares it with the ideal path through each word's letters, then weighs
/// how common the word is. (The idea of SHARK², Kristensson & Zhai 2004, with an elastic match between the paths.)
public struct SwipeDecoder: Sendable {
    /// Tuned with `Tools/swipe/eval` on recorded swipes.
    public struct Tuning: Sendable {
        /// Letters nearest the start (and the end) that a word may start (end) with.
        public var endKeys = 8
        /// Distance from the ideal path that costs nothing: nobody hits the middle of every key.
        public var slack: Float = 0.3
        /// Weight of the path against how common the word is.
        public var path: Float = 15
        /// Weight of a letter the path never came near.
        public var miss: Float = 0.67
        /// Extra weight of the first and last letter.
        public var start: Float = 3.4
        public var end: Float = 1.5
        /// Weight of being longer or shorter than the ideal path.
        public var length: Float = 1.5
        public var commonness: Float = 0.05
        /// How far the two paths may run out of step, in points.
        public var band = 3
        /// Weight of the time spent away from a word's letters: fingers slow down at the letters they mean.
        public var away: Float = 2
        /// What lingering on a double letter earns at most. Not lingering costs nothing: most people don't.
        public var double: Float = 2.5
        /// How much of that counts when the double letter ends the word: people rest there before they lift.
        public var doubleAtEnd: Float = 0.75
        /// Lingering starts at this many times the time spent on the average other letter.
        public var linger: Float = 1
        /// A clear hold asks for the double letter: "too", not "to". It lasts that many seconds, and that many times
        /// the time spent on the average other letter (slow swipers linger everywhere).
        public var holdTime: Float = 0.4
        public var holdRatio: Float = 1.5
        /// The most a held word may cost over the one on the same path it replaces.
        public var hold: Float = 3
        /// How much rarer it may be. People also rest on a word's last letter before they lift: "in" is not "inn".
        public var holdRarer: Float = 60

        public init() {}
    }

    /// A word that isn't in the list: one the user taught the keyboard, or a contact's name.
    public struct ExtraWord: Sendable {
        public let text: String
        fileprivate let letters: [Int]
        fileprivate let commonness: Float

        /// Nil when there is nothing to swipe: fewer than two different letters, or letters QWERTY doesn't have.
        public init?(_ text: String, commonness: Float = 100) {
            let bytes = Array(text.utf8)
            guard bytes.count <= 40, bytes.allSatisfy({ 97...122 ~= $0 | 0x20 || $0 == 0x27 }) else { return nil }
            var letters = [Int](repeating: 0, count: 40)
            let count = bytes.withUnsafeBytes { SwipeDecoder.letters(of: $0, into: &letters) }
            guard count > 1 else { return nil }
            self.text = text
            self.letters = Array(letters.prefix(count))
            self.commonness = commonness
        }
    }

    public struct Guess: Sendable, Equatable {
        public let word: String
        /// Lower is better.
        public let cost: Float
    }

    static let points = 32
    /// A letter this far from the whole path rules a word out.
    fileprivate static let farthestMiss: Float = 1.5

    private let words: SwipeWords
    public var layout: SwipeLayout
    public var tuning: Tuning

    public init(words: SwipeWords, layout: SwipeLayout, tuning: Tuning = Tuning()) {
        self.words = words
        self.layout = layout
        self.tuning = tuning
    }

    /// Best first. `path` is in key widths, in the layout's coordinates.
    /// - Parameter bonus: what else speaks for a word (the words before it, the user's habits); lowers its cost.
    /// - Parameter times: when the finger was at each point, in seconds.
    public func guesses(for path: [SIMD2<Float>], times: [TimeInterval] = [], limit: Int = 4, extras: [ExtraWord] = [],
                        bonus: ((String) -> Float)? = nil) -> [Guess] {
        guard let first = path.first, let last = path.last else { return [] }
        // With a bonus, the best few by path are kept and then weighed again. An extra word may be in the list too.
        let pace = Pace(self, path: path, times: times)
        var search = Search(self, path: path, kept: bonus == nil && extras.isEmpty && pace == nil ? limit : max(limit, 24))
        let starts = nearest(to: first), ends = nearest(to: last)
        var letters = [Int](repeating: 0, count: 40)

        return words.read { reader in
            for start in starts {
                for end in ends {
                    let edges = tuning.start * start.cost + tuning.end * end.cost
                    for word in reader.group(first: start.letter, last: end.letter) {
                        let known = edges + tuning.commonness * (255 - reader.commonness(word))
                        // Most common first, so nothing after this one in the group can do better either.
                        if known >= search.worst { break }
                        let count = Self.letters(of: reader.text(word), into: &letters)
                        search.consider(word, letters, count: count, known: known)
                    }
                }
            }
            for (i, extra) in extras.enumerated() {
                guard let start = starts.first(where: { $0.letter == extra.letters.first }),
                      let end = ends.first(where: { $0.letter == extra.letters.last }) else { continue }
                search.consider(reader.count + i, extra.letters, count: extra.letters.count,
                                known: tuning.start * start.cost + tuning.end * end.cost
                                    + tuning.commonness * (255 - extra.commonness))
            }
            var guesses = search.best.map { found in
                let text = found.word < reader.count ? String(decoding: reader.text(found.word), as: UTF8.self)
                                                     : extras[found.word - reader.count].text
                return Guess(word: text, cost: found.cost + (pace?.cost(of: text) ?? 0) - (bonus?(text) ?? 0))
            }
            guesses.sort { $0.cost < $1.cost }
            if let pace, let first = guesses.first, !pace.holds(first.word),
               let held = guesses.firstIndex(where: {
                   $0.cost < first.cost + tuning.hold && pace.holds($0.word) && Self.isOnSamePath($0.word, first.word)
                       && !isMuchRarer($0.word, than: first.word)
               }) {
                guesses.insert(guesses.remove(at: held), at: 0)
            }
            var seen: Set<String> = []
            return Array(guesses.filter { seen.insert($0.word.lowercased()).inserted }.prefix(limit))
        }
    }

    /// Where the finger spent its time.
    private struct Pace {
        private let tuning: Tuning
        /// The letters near each piece of the path (a bit each), and how long the finger took over it.
        private var pieces: [(near: UInt32, time: Float)] = []
        private var total: Float = 0

        init?(_ decoder: SwipeDecoder, path: [SIMD2<Float>], times: [TimeInterval]) {
            tuning = decoder.tuning
            guard times.count == path.count, path.count > 1, tuning.away > 0 || tuning.double > 0 else { return nil }
            for i in 1..<path.count {
                let time = Float(max(0, times[i] - times[i - 1])), middle = (path[i] + path[i - 1]) / 2
                var near: UInt32 = 0
                for (letter, center) in decoder.layout.centers.enumerated() where length(center - middle) < 0.7 {
                    near |= 1 << UInt32(letter)
                }
                if near == pieces.last?.near { pieces[pieces.count - 1].time += time } else { pieces.append((near, time)) }
                total += time
            }
            guard total > 0 else { return nil }
        }

        /// Whether the finger clearly stopped on this word's double letter.
        func holds(_ word: String) -> Bool {
            let (there, elsewhere) = lingering(on: letters(of: word))
            return there > tuning.holdTime && there > tuning.holdRatio * elsewhere
        }

        func cost(of word: String) -> Float {
            let letters = letters(of: word)
            let on = pieces.reduce(0) { $1.near & letters.all != 0 ? $0 + $1.time : $0 }
            var cost = tuning.away * (1 - on / total)
            if letters.doubled != 0 {
                let (there, elsewhere) = lingering(on: letters)
                cost -= tuning.double * (letters.endsDoubled ? tuning.doubleAtEnd : 1) * min(1.5, max(0, log(max(there, 0.001) / max(elsewhere, 0.001) / tuning.linger)))
            }
            return cost
        }

        /// Seconds on the average double letter, and on the average other one.
        private func lingering(on letters: Letters) -> (there: Float, elsewhere: Float) {
            let doubles = Float(letters.doubled.nonzeroBitCount)
            guard doubles > 0 else { return (0, 0) }
            let time = pieces.reduce(0) { $1.near & letters.doubled != 0 ? $0 + $1.time : $0 }
            return (time / doubles, (total - time) / max(1, letters.count - doubles))
        }

        /// A bit for each letter; a double one counts once.
        private typealias Letters = (all: UInt32, doubled: UInt32, count: Float, endsDoubled: Bool)

        private func letters(of word: String) -> Letters {
            var all: UInt32 = 0, doubled: UInt32 = 0, last: UInt32 = 0, endsDoubled = false
            var count: Float = 0
            for byte in word.utf8 {
                let letter = Int(byte | 0x20) - 97
                guard 0..<26 ~= letter else { continue }
                let bit = UInt32(1) << UInt32(letter)
                endsDoubled = bit == last
                if endsDoubled { doubled |= bit } else { count += 1 }
                all |= bit
                last = bit
            }
            return (all, doubled, count, endsDoubled)
        }
    }

    /// One swipe against many words, keeping the best.
    private struct Search {
        private let layout: SwipeLayout
        private let tuning: Tuning
        private let swipe: [SIMD2<Float>]
        private let swipeLength: Float
        /// How far each letter is from the nearest part of the path.
        private let misses: [Float]
        private let kept: Int
        private var ideal = [SIMD2<Float>](repeating: .zero, count: points)
        private(set) var best: [(word: Int, cost: Float)] = []
        /// A word must cost less than this to be kept.
        private(set) var worst = Float.infinity

        init(_ decoder: SwipeDecoder, path: [SIMD2<Float>], kept: Int) {
            layout = decoder.layout
            tuning = decoder.tuning
            self.kept = kept
            let swipe = resample(path)
            self.swipe = swipe
            swipeLength = length(path)
            misses = decoder.layout.centers.map { distance(from: $0, to: swipe) }
        }

        mutating func consider(_ word: Int, _ letters: [Int], count: Int, known: Float) {
            guard count > 1, known < worst else { return }
            var missed: Float = 0
            var idealLength: Float = 0
            var farthest: Float = 0
            for i in 0..<count {
                let miss = misses[letters[i]]
                farthest = max(farthest, miss)
                missed += max(0, miss - tuning.slack)
                if i > 0 { idealLength += length(layout.centers[letters[i]] - layout.centers[letters[i - 1]]) }
            }
            guard farthest < farthestMiss, idealLength < swipeLength * 1.8 + 1.5,
                  swipeLength < idealLength * 1.8 + 2.5 else { return }
            let lengthCost = tuning.length * abs(log((swipeLength + 1) / (idealLength + 1)))
            let cheap = known + tuning.miss * missed + lengthCost
            guard cheap < worst else { return }

            layout.idealPath(letters, count: count, length: idealLength, into: &ideal)
            let room = (worst - cheap) / tuning.path * Float(points)
            guard let warped = warp(swipe, ideal, slack: tuning.slack, band: tuning.band, limit: room) else { return }
            let cost = cheap + tuning.path * warped / Float(points)
            guard cost < worst else { return }
            best.insert((word, cost), at: best.firstIndex { cost < $0.cost } ?? best.count)
            if best.count > kept { best.removeLast() }
            if best.count == kept { worst = best[kept - 1].cost }
        }
    }

    /// Never for the user's own words, which the list lacks.
    private func isMuchRarer(_ word: String, than other: String) -> Bool {
        guard let commonness = words.commonness(of: word.lowercased()),
              let others = words.commonness(of: other.lowercased()) else { return false }
        return commonness < others - tuning.holdRarer
    }

    private func nearest(to point: SIMD2<Float>) -> [(letter: Int, cost: Float)] {
        layout.centers.enumerated()
            .map { (letter: $0.offset, cost: max(0, Self.length($0.element - point) - tuning.slack)) }
            .sorted { $0.cost < $1.cost }.prefix(tuning.endKeys).map { $0 }
    }

    private static func isOnSamePath(_ a: String, _ b: String) -> Bool {
        func path(_ word: String) -> ArraySlice<Int> {
            var word = word, out = [Int](repeating: 0, count: 40)
            let count = word.withUTF8 { letters(of: UnsafeRawBufferPointer($0), into: &out) }
            return out.prefix(count)
        }
        return path(a) == path(b)
    }

    /// The keys a word goes through: no apostrophes, and a double letter once. Returns how many.
    fileprivate static func letters(of text: UnsafeRawBufferPointer, into letters: inout [Int]) -> Int {
        var count = 0
        for byte in text {
            let letter = Int(byte | 0x20) - 97
            guard 0..<26 ~= letter, count == 0 || letters[count - 1] != letter, count < letters.count else { continue }
            letters[count] = letter
            count += 1
        }
        return count
    }

    // MARK: - Paths

    fileprivate static func length(_ v: SIMD2<Float>) -> Float { (v * v).sum().squareRoot() }

    static func length(_ path: [SIMD2<Float>]) -> Float {
        zip(path, path.dropFirst()).reduce(0) { $0 + length($1.1 - $1.0) }
    }

    /// `points` points at equal steps along the path, however fast the finger went.
    static func resample(_ path: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let step = length(path) / Float(points - 1)
        guard step > 0 else { return Array(repeating: path[0], count: points) }
        var out = [path[0]]
        out.reserveCapacity(points)
        var walked: Float = 0
        for (a, b) in zip(path, path.dropFirst()) {
            let piece = length(b - a)
            guard piece > 0 else { continue }
            while out.count < points - 1, Float(out.count) * step <= walked + piece {
                out.append(a + (b - a) * ((Float(out.count) * step - walked) / piece))
            }
            walked += piece
        }
        while out.count < points { out.append(path[path.count - 1]) }
        return out
    }

    /// From a point to the nearest piece of a path.
    fileprivate static func distance(from point: SIMD2<Float>, to path: [SIMD2<Float>]) -> Float {
        var best = Float.infinity
        for i in 1..<path.count {
            let a = path[i - 1], ab = path[i] - a
            let square = (ab * ab).sum()
            let t = square > 0 ? min(1, max(0, ((point - a) * ab).sum() / square)) : 0
            let v = a + ab * t - point
            best = min(best, (v * v).sum())
        }
        return best.squareRoot()
    }

    /// The least total distance between two paths when either may lag a little (dynamic time warping). Nil once it
    /// passes `limit`.
    fileprivate static func warp(_ a: [SIMD2<Float>], _ b: [SIMD2<Float>], slack: Float, band: Int, limit: Float) -> Float? {
        let n = points
        return withUnsafeTemporaryAllocation(of: Float.self, capacity: 2 * (n + 2)) { cells in
            cells.initialize(repeating: .infinity)
            var before = 0, now = n + 2 // each row has a border cell at either side
            cells[before] = 0
            for i in 0..<n {
                let low = max(0, i - band), high = min(n - 1, i + band)
                cells[now + low] = .infinity
                var least = Float.infinity
                for j in low...high {
                    let reached = min(cells[before + j], cells[before + j + 1], cells[now + j])
                    let cost = reached + max(0, length(a[i] - b[j]) - slack)
                    cells[now + j + 1] = cost
                    least = min(least, cost)
                }
                cells[now + high + 2] = .infinity
                if least > limit { return nil }
                swap(&before, &now)
            }
            return cells[before + n]
        }
    }
}

// MARK: - Habits

extension SwipeDecoder {
    /// What speaks for a word besides its path: what usually follows `previous` (lowercased), and what the user types.
    /// Only enough to decide between close words, however much they have typed: more made guesses worse.
    /// - Parameter lean: which language the text before is in, from `OwnWords.lean`.
    public static func familiarity(after previous: String?, learned: LearnedWords, own: OwnWords? = nil, lean: Float = 0,
                                   weight: Float = 3) -> (String) -> Float {
        let following = previous.flatMap { CommonWords.following[$0] } ?? []
        let usesOfPrevious = Float(previous.map(learned.uses(of:)) ?? 0)
        return { word in
            let word = word.lowercased()
            var score = min(0.8, 0.2 * log2(1 + Float(learned.uses(of: word))))
            // How often this word is what came next, not just how often it did.
            score += 4.8 * (Float(learned.uses(of: word, after: previous)) / (usesOfPrevious + 5)).squareRoot()
            if let place = following.firstIndex(of: word) { score += 1.2 - 0.1 * Float(place) }
            if lean != 0, own?.contains(word) == true { score += weight * lean }
            return score
        }
    }
}

extension LearnedWords {
    /// The words used often enough to be swiped, as the user writes them. Not only English ones.
    public var swipeWords: [SwipeDecoder.ExtraWord] {
        words.values.filter { $0.uses >= Self.minUsesWhenUnknown }.compactMap { SwipeDecoder.ExtraWord($0.text) }
    }

    /// How the user writes a word, if they have.
    public func written(_ word: String) -> String { text(for: word.lowercased()) ?? word }
}
