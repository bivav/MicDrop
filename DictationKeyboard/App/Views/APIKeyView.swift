import DictationCore
import SwiftUI

struct APIKeyView: View {
    @Environment(AppModel.self) private var model
    @State private var input = ""
    @State private var replacing = false
    @State private var message: String?
    @State private var messageIsError = false
    @State private var busy = false

    var body: some View {
        Form {
            if let masked = model.maskedKey, !replacing {
                Section("Saved key") {
                    Text(masked).font(.body.monospaced())
                    Button("Replace") { replacing = true; message = nil }
                    Button("Delete", role: .destructive, action: delete)
                }
                .themedCard()
            } else {
                Section("OpenAI API key") {
                    SecureField("sk-…", text: $input)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("Save", action: save).disabled(input.isEmpty || busy)
                    if replacing { Button("Cancel") { replacing = false; input = "" } }
                }
                .themedCard()
            }
            if let message {
                Section { Text(message).foregroundStyle(messageIsError ? .red : .green) }
                    .themedCard()
            }
        }
        .themedBackground()
    }

    private func save() {
        guard let key = APIKeyFormat.normalized(input) else {
            show("That doesn't look like an OpenAI key", error: true)
            return
        }
        let store = KeychainStore.shared()
        do { try store.write(key) } catch { show("Couldn't save the key to the Keychain", error: true); return }
        input = ""
        replacing = false
        model.refreshKey()
        busy = true
        Task {
            defer { busy = false }
            do throws(DictationError) {
                try await OpenAIClient(secrets: store).validateKey()
                show("✓ Key works", error: false)
            } catch {
                if case .invalidAPIKey = error {
                    show("Saved, but OpenAI rejected it — check the key", error: true)
                } else {
                    show("Saved. Couldn't verify right now: \(error.chipText)", error: true)
                }
            }
        }
    }

    private func delete() {
        do { try KeychainStore.shared().delete(); show("Key deleted", error: false) }
        catch { show("Couldn't delete the key", error: true) }
        model.refreshKey()
    }

    private func show(_ text: String, error: Bool) { message = text; messageIsError = error }
}
