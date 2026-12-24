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
                Section(Strings.KeyEntry.saved) {
                    Text(masked).font(.body.monospaced())
                    Button(Strings.KeyEntry.replace) { replacing = true; message = nil }
                    Button(Strings.KeyEntry.delete, role: .destructive, action: delete)
                }
                .themedCard()
            } else {
                Section(Strings.KeyEntry.field) {
                    SecureField(Strings.KeyEntry.example, text: $input)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button(Strings.KeyEntry.save, action: save).disabled(input.isEmpty || busy)
                    if replacing { Button(Strings.KeyEntry.cancel) { replacing = false; input = "" } }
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
            show(Strings.KeyEntry.wrongFormat, error: true)
            return
        }
        let store = KeychainStore.shared()
        do { try store.write(key) } catch { show(Strings.KeyEntry.cannotSave, error: true); return }
        input = ""
        replacing = false
        model.refreshKey()
        busy = true
        Task {
            defer { busy = false }
            do throws(DictationError) {
                try await OpenAIClient(secrets: store).validateKey()
                show(Strings.KeyEntry.works, error: false)
            } catch {
                show(Self.problem(error), error: true)
            }
        }
    }

    private static func problem(_ error: DictationError) -> String {
        switch error {
        case .invalidAPIKey: Strings.KeyEntry.rejected
        case .noCredit: Strings.KeyEntry.noCredit
        case .spendLimit: Strings.KeyEntry.spendLimit
        case .notAllowed: Strings.KeyEntry.notAllowed
        case .unsupportedPlace: Strings.KeyEntry.unsupportedPlace
        case .busy: Strings.KeyEntry.busy
        case .network: Strings.KeyEntry.offline
        case .timeout, .server, .emptyResponse, .missingAPIKey: Strings.KeyEntry.notChecked
        }
    }

    private func delete() {
        do { try KeychainStore.shared().delete(); show(Strings.KeyEntry.deleted, error: false) }
        catch { show(Strings.KeyEntry.cannotDelete, error: true) }
        model.refreshKey()
    }

    private func show(_ text: String, error: Bool) { message = text; messageIsError = error }
}
