import DictationCore
import Foundation

extension HistoryStore {
    /// When the app opens, nothing listens or writes yet. So what looks like it was interrupted: MicDrop was closed meanwhile.
    /// It waits on the card for "Try again".
    func keepInterrupted() {
        for var record in all() where record.status == .recording || record.status == .pending {
            let size = try? audioURL(for: record.id).resourceValues(forKeys: [.fileSizeKey]).fileSize
            if record.status == .recording, size == nil || size == 0 { try? delete(id: record.id); continue }
            record.status = .pending
            record.processingUntil = nil
            try? update(record)
        }
    }
}
