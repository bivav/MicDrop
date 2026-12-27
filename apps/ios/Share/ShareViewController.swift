import DictationCore
import SwiftUI
import UIKit

/// MicDrop among the apps that a sound file can be shared to: see `shared/features/voice-notes.md`. It saves the file and
/// goes. It has no right to the OpenAI key.
final class ShareViewController: UIViewController {
    private let card = ShareCard.State()
    private var saving: Task<String?, Never>?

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
        let files = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        saving = Task { await SharedSounds.save(files, to: .shared()) } // while iOS still brings the sheet
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let saving else { return }
        self.saving = nil
        Task {
            guard let outcome = ShareCard.Outcome(problem: await saving.value, isReadAloud: UIAccessibility.isVoiceOverRunning) else { return finish() }
            withAnimation { card.outcome = outcome }
            UIAccessibility.post(notification: .announcement, argument: outcome.text)
            try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 5 : 2.2)) // not in shared/design: only the iPhone has it
            finish()
        }
    }

    private func finish() {
        guard let context = extensionContext, !card.isDone else { return }
        card.isDone = true
        context.completeRequest(returningItems: nil)
    }
}

/// iOS shows it as a sheet, however little is on it. It works on it, and goes. Only what went wrong is told; a tap closes it.
struct ShareCard: View {
    struct Outcome {
        let text: String, isSaved: Bool

        /// Nil when there is nothing to tell: it is saved, and the keyboard shows it. With VoiceOver that is said.
        init?(problem: String?, isReadAloud: Bool) {
            if problem == nil, !isReadAloud { return nil }
            (text, isSaved) = (problem ?? Strings.VoiceNote.saved, problem == nil)
        }
    }

    @Observable @MainActor final class State {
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
        .onTapGesture { if state.outcome != nil { close() } }
    }
}
