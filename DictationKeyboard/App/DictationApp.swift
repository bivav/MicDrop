import AVFAudio
import SwiftUI

@main
struct DictationApp: App {
    var body: some Scene {
        WindowGroup {
            SpikeView()
        }
    }
}

/// Spike container UI: grants the microphone permission the keyboard's web view relies on.
struct SpikeView: View {
    @State private var permission = AVAudioApplication.shared.recordPermission

    var body: some View {
        VStack(spacing: 16) {
            Text("Microphone: \(label(for: permission))")
            Button("Allow microphone") {
                Task {
                    _ = await AVAudioApplication.requestRecordPermission()
                    permission = AVAudioApplication.shared.recordPermission
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private func label(for permission: AVAudioApplication.recordPermission) -> String {
        switch permission {
        case .granted: "granted"
        case .denied: "denied"
        case .undetermined: "not asked yet"
        @unknown default: "unknown"
        }
    }
}
