import Foundation

public struct DictationRecord: Codable, Identifiable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case recording, pending, transcribeFailed, rawOnly, done, empty }

    public let id: UUID
    public let createdAt: Date
    public var duration: TimeInterval
    public var raw: String?
    public var cleaned: String?
    public var status: Status
    public var rawMode: Bool
    public var mimeType: String
    public var lastError: String?
    /// Lease held by the process currently running this record through the pipeline (keyboard or app); while it is
    /// in the future no other process may process the record. Optional so records written before it existed decode.
    public var processingUntil: Date?
    /// Someone else's words, shared from another app. Nil for a dictation.
    public var isVoiceNote: Bool?
    /// A voice note that wasn't closed above the keys.
    public var isUnread: Bool?

    public init(id: UUID = UUID(), createdAt: Date = Date(), duration: TimeInterval = 0, raw: String? = nil,
                cleaned: String? = nil, status: Status = .recording, rawMode: Bool = false,
                mimeType: String, lastError: String? = nil, processingUntil: Date? = nil,
                isVoiceNote: Bool? = nil, isUnread: Bool? = nil) {
        self.id = id; self.createdAt = createdAt; self.duration = duration; self.raw = raw; self.cleaned = cleaned
        self.status = status; self.rawMode = rawMode; self.mimeType = mimeType; self.lastError = lastError
        self.processingUntil = processingUntil; self.isVoiceNote = isVoiceNote; self.isUnread = isUnread
    }

    /// True while another process holds the processing lease.
    public func isLeased(at now: Date) -> Bool {
        processingUntil.map { $0 > now } ?? false
    }
}
