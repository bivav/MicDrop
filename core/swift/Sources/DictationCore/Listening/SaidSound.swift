import AVFoundation

/// The sound of one sentence, as it is kept while it is said and as it is sent: `LiveSession.rate`, 16 bit, mono.
public enum SaidSound {
    /// While it is said it is a WAV file: what is in it can be read at any time, also after a crash.
    public static let mimeType = "audio/wav"
    static let headerBytes = 44

    /// What a WAV file begins with. How long it is isn't known yet: `closed` puts that in.
    public static let header = header(bytes: .max - 36)

    private static func header(bytes: UInt32) -> Data {
        var data = Data()
        func add(_ text: String) { data.append(contentsOf: text.utf8) }
        func add(_ number: some FixedWidthInteger) { withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } }
        let rate = UInt32(LiveSession.rate)
        add("RIFF"); add(bytes + 36); add("WAVE")
        add("fmt "); add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(rate); add(rate * 2); add(UInt16(2)); add(UInt16(16))
        add("data"); add(bytes)
        return data
    }

    /// The same WAV file, which says how long it is.
    static func closed(_ file: Data) -> Data {
        guard file.prefix(4) == Data("RIFF".utf8), file.count >= headerBytes else { return file }
        return header(bytes: UInt32(file.count - headerBytes)) + file.dropFirst(headerBytes)
    }

    /// As AAC, a sixth of the size: on a slow connection the words come seconds sooner. Nil when that can't be made, and then the
    /// WAV file is sent.
    public static func small(_ file: URL) -> (sound: Data, mimeType: String)? {
        let new = FileManager.default.temporaryDirectory.appendingPathComponent("said-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: new) }
        guard let sound = try? Data(contentsOf: file, options: .mappedIfSafe).dropFirst(headerBytes), sound.count > 1,
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(LiveSession.rate), channels: 1, interleaved: true),
              let output = try? AVAudioFile(forWriting: new, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: LiveSession.rate,
                                                                       AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000],
                                            commonFormat: .pcmFormatInt16, interleaved: true) else { return nil }
        var rest = sound
        while rest.count > 1 { // a second at a time
            let piece = rest.prefix(LiveSession.rate * 2), count = piece.count / 2
            rest = rest.dropFirst(piece.count)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let samples = buffer.int16ChannelData?[0] else { return nil }
            buffer.frameLength = AVAudioFrameCount(count)
            piece.prefix(count * 2).copyBytes(to: UnsafeMutableRawBufferPointer(start: samples, count: count * 2))
            do { try output.write(from: buffer) } catch { return nil }
        }
        output.close()
        return (try? Data(contentsOf: new)).flatMap { $0.isEmpty ? nil : ($0, "audio/mp4") }
    }
}
