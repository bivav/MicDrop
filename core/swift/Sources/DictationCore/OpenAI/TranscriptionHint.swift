import Foundation

public enum TranscriptionHint {
    /// Unstructured context sent as the transcription `prompt` (no `language` is sent).
    public static let `default` = Prompts.transcription
}
