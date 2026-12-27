import Foundation

/// Which kind of sound a file from another app is. Its name can be wrong or missing, so its first bytes tell.
public enum SoundFile {
    /// The most OpenAI takes.
    public static let mostBytes = 25_000_000
    /// As many bytes as `type(start:)` looks at.
    public static let startLength = 12

    /// Nil for a kind that OpenAI doesn't take, or that isn't sound.
    public static func type(start: Data) -> String? {
        let bytes = [UInt8](start.prefix(startLength))
        func has(_ text: String, at place: Int = 0) -> Bool { bytes.dropFirst(place).starts(with: Array(text.utf8)) }
        if has("OggS") { return "audio/ogg" }
        // QuickTime (Voice Memos can make it) and phones' old 3GP look alike, but aren't MP4.
        if has("ftyp", at: 4) { return has("qt", at: 8) || has("3g", at: 8) ? nil : "audio/mp4" }
        if has("RIFF"), has("WAVE", at: 8) { return "audio/wav" }
        if has("fLaC") { return "audio/flac" }
        if bytes.starts(with: [0x1A, 0x45, 0xDF, 0xA3]) { return "audio/webm" }
        // Without a layer it is AAC.
        if has("ID3") || bytes.count > 1 && bytes[0] == 0xFF && bytes[1] & 0xE0 == 0xE0 && bytes[1] & 0x06 != 0 { return "audio/mpeg" }
        return nil
    }

    /// OpenAI goes by the name of the file.
    static func ending(_ mimeType: String) -> String {
        ["ogg", "wav", "webm", "flac"].first(where: mimeType.contains) ?? (mimeType.contains("mpeg") ? "mp3" : "m4a")
    }
}
