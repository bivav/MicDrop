import AudioToolbox
import DictationCore
import Foundation

/// The same sound in a file that OpenAI takes: bare AAC isn't on its list. Nothing is encoded again, so it is quick and loses
/// nothing.
enum M4A {
    /// A new temporary file. Nil when there is no sound in `file`. Throws when it can't be written.
    static func copy(of file: URL) throws(DictationError) -> URL? {
        var opened: AudioFileID?
        guard AudioFileOpenURL(file as CFURL, .readPermission, kAudioFileAAC_ADTSType, &opened) == noErr, let input = opened else { return nil }
        defer { AudioFileClose(input) }
        var format = AudioStreamBasicDescription(), size = UInt32(MemoryLayout.size(ofValue: format)), largest: UInt32 = 0
        guard AudioFileGetProperty(input, kAudioFilePropertyDataFormat, &size, &format) == noErr else { return nil }
        size = UInt32(MemoryLayout.size(ofValue: largest))
        guard AudioFileGetProperty(input, kAudioFilePropertyMaximumPacketSize, &size, &largest) == noErr, largest > 0 else { return nil }

        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-\(UUID().uuidString).m4a")
        var created: AudioFileID?
        guard AudioFileCreateWithURL(copy as CFURL, kAudioFileM4AType, &format, .eraseFile, &created) == noErr, let output = created else { throw .server(0) }
        var packets: Int64 = 0
        do throws(DictationError) {
            defer { AudioFileClose(output) } // which makes it readable
            try copyCookie(from: input, to: output)
            packets = try copyPackets(from: input, to: output, largest: largest)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
        guard packets > 0 else { try? FileManager.default.removeItem(at: copy); return nil }
        return copy
    }

    /// What a player has to know about the sound before the first packet.
    private static func copyCookie(from input: AudioFileID, to output: AudioFileID) throws(DictationError) {
        var size: UInt32 = 0
        guard AudioFileGetPropertyInfo(input, kAudioFilePropertyMagicCookieData, &size, nil) == noErr, size > 0 else { return }
        let cookie = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 1)
        defer { cookie.deallocate() }
        guard AudioFileGetProperty(input, kAudioFilePropertyMagicCookieData, &size, cookie) == noErr else { return }
        guard AudioFileSetProperty(output, kAudioFilePropertyMagicCookieData, size, cookie) == noErr else { throw .server(0) }
    }

    /// How many there were. One that was cut off at the end is left out.
    private static func copyPackets(from input: AudioFileID, to output: AudioFileID, largest: UInt32) throws(DictationError) -> Int64 {
        let atOnce: UInt32 = 256, room = largest * atOnce
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: Int(room), alignment: 16)
        let sizes = UnsafeMutablePointer<AudioStreamPacketDescription>.allocate(capacity: Int(atOnce))
        defer { bytes.deallocate(); sizes.deallocate() }
        var done: Int64 = 0
        while true {
            var count = atOnce, size = room
            _ = AudioFileReadPacketData(input, false, &size, sizes, done, &count, bytes) // says it is at the end together with the last ones
            guard count > 0 else { return done }
            guard AudioFileWritePackets(output, false, size, sizes, done, &count, bytes) == noErr else { throw .server(0) }
            done += Int64(count)
        }
    }
}
