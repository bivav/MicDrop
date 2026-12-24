import Foundation
import Testing
@testable import DictationCore

struct WebCacheTests {
    /// Earlier versions left the key in these files.
    @Test func erasesWhatWasKeptAndNothingElse() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        for path in ["Cache.db", "Cache.db-wal", "Cache.db-shm", "fsCachedData/B889", "com.apple.metal/functions.data"] {
            let url = dir.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("Bearer sk-old".utf8).write(to: url)
        }
        WebCache.erase(in: dir)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["com.apple.metal"])
        WebCache.erase(in: dir) // nothing left to erase
    }
}
