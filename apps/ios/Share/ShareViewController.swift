import DictationCore
import SwiftUI
import UIKit

/// MicDrop among the apps that a sound file can be shared to: see `shared/features/voice-notes.md`. It saves the file, says so and
/// goes. It has no right to the OpenAI key.
final class ShareViewController: UIViewController {
    private let card = ShareCard.State()
    private var hasStarted = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let host = UIHostingController(rootView: ShareCard(state: card) { [weak self] in self?.finish() })
        host.view.backgroundColor = .clear
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStarted else { return }
        hasStarted = true
        let files = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        Task {
            let problem = await SharedSounds.save(files, to: .shared())
            withAnimation { card.outcome = .init(text: problem ?? Strings.VoiceNote.saved, isSaved: problem == nil) }
            UIAccessibility.post(notification: .announcement, argument: problem ?? Strings.VoiceNote.saved)
            try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 5 : 2.2)) // not in shared/design: only the iPhone has it
            finish()
        }
    }

    private func finish() {
        guard let context = extensionContext, card.outcome != nil, !card.isDone else { return }
        card.isDone = true
        context.completeRequest(returningItems: nil)
    }
}

/// iOS shows it as a sheet, however little is on it. It works on it, and then what came of it. A tap closes it.
struct ShareCard: View {
    @Observable @MainActor final class State {
        struct Outcome { let text: String, isSaved: Bool }
        var outcome: Outcome?
        var isDone = false
    }

    let state: State
    let close: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            if let outcome = state.outcome {
                Image(systemName: outcome.isSaved ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 56)) // not in shared/design: only the iPhone has it
                    .transition(.symbolEffect(.drawOn))
                Text(outcome.text).font(.title3).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
    }
}
