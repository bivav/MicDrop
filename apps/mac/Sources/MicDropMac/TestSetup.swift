import DictationCore
import Foundation

/// What is different while ./selftest.sh runs. The app that people install has no code that makes one (`SelfTest`), so no
/// other program can start it with a sound of its own and spend money with the saved key.
struct TestSetup {
    let folder: URL
    /// This file is "heard" instead of the microphone.
    let audio: URL
    /// A pretend OpenAI on this Mac, with a made-up key.
    let server: URL?
    let fakeKey: SecretStore?
    /// The microphone for listening by itself: what is recorded, and what is heard in it.
    let ear: Recorder
    let sound: any SoundSource
    let run: @MainActor (AppController) -> Void
}
