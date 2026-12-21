import Foundation

/// The words a swipe can become, with how common each is. One read-only file, made by `Tools/swipe/build-words.py`
/// and memory-mapped, so its pages don't count toward the keyboard's memory limit.
///
/// Little-endian: "SWL1" · word count · where each (first letter, last letter) group starts · where each word's text
/// starts · commonness (1 byte each) · the texts. Groups list their most common words first.
public struct SwipeWords: Sendable {
    static let groupCount = 26 * 26
    private static let headerSize = 8

    let data: Data
    public let count: Int

    /// Nil when it isn't such a file.
    public init?(_ data: Data) {
        guard data.count > Self.headerSize, data.prefix(4) == Data("SWL1".utf8) else { return nil }
        let count = data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) }
        let textsStart = Self.headerSize + 4 * (Self.groupCount + 1) + 4 * (count + 1) + count
        guard data.count >= textsStart else { return nil }
        let textLength = data.withUnsafeBytes {
            Int($0.loadUnaligned(fromByteOffset: textsStart - count - 4, as: UInt32.self))
        }
        guard data.count == textsStart + textLength else { return nil }
        self.data = data
        self.count = count
    }

    public init?(contentsOf url: URL) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        self.init(data)
    }

    /// Fast access for the length of one search.
    struct Reader {
        let count: Int
        private let bytes: UnsafeRawBufferPointer
        private let textStarts, commonnesses, texts: Int

        init(_ bytes: UnsafeRawBufferPointer, count: Int) {
            self.count = count
            self.bytes = bytes
            textStarts = headerSize + 4 * (groupCount + 1)
            commonnesses = textStarts + 4 * (count + 1)
            texts = commonnesses + count
        }

        private func number(at offset: Int) -> Int { Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }

        /// The words from `first` to `last` (0 = a … 25 = z).
        func group(first: Int, last: Int) -> Range<Int> {
            let i = headerSize + 4 * (first * 26 + last)
            return number(at: i)..<number(at: i + 4)
        }

        /// 1...255, on a log scale.
        func commonness(_ word: Int) -> Float { Float(bytes[commonnesses + word]) }

        func text(_ word: Int) -> UnsafeRawBufferPointer {
            let i = textStarts + 4 * word
            return UnsafeRawBufferPointer(rebasing: bytes[(texts + number(at: i))..<(texts + number(at: i + 4))])
        }
    }

    /// Every word, for tools and tests.
    public func all() -> [String] {
        read { reader in (0..<count).map { String(decoding: reader.text($0), as: UTF8.self) } }
    }

    func read<T>(_ body: (Reader) -> T) -> T {
        data.withUnsafeBytes { body(Reader($0, count: count)) }
    }
}
