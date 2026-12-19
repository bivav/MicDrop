import Foundation

public enum TranscriptionHint {
    /// Unstructured context sent as the transcription `prompt` (no `language` is sent).
    public static let `default` = "Casual chat speech. The speaker mixes English with Nepali or Hindi. Write Nepali and Hindi words in romanized Latin script the way people text, e.g. \"k cha bro, kata ho? ta kaha chas?\", \"kya kar raha hai yaar, tu kab aayega?\" — never Devanagari. Keep pronouns exactly as spoken (ta, timi, tapai, tu, tum, aap)."
}
