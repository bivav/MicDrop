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

    public init(id: UUID = UUID(), createdAt: Date = Date(), duration: TimeInterval = 0, raw: String? = nil,
                cleaned: String? = nil, status: Status = .recording, rawMode: Bool = false,
                mimeType: String, lastError: String? = nil) {
        self.id = id; self.createdAt = createdAt; self.duration = duration; self.raw = raw; self.cleaned = cleaned
        self.status = status; self.rawMode = rawMode; self.mimeType = mimeType; self.lastError = lastError
    }
}
