import Foundation

public enum TranscriptionHint {
    /// Unstructured context sent as the transcription `prompt`.
    public static let `default` = Prompts.transcription
    /// What people speak with Spoken Language, as OpenAI names it.
    static let languages = Prompts.spokenLanguages.components(separatedBy: ", ")
}
