import DictationCore
import SwiftUI

/// The system's own pages: white groups on light grey, without headings, a small grey line below where one needs it. Nothing
/// on them opens another page. Only Mochi and the black of the main button are MicDrop's, so everything follows light, dark,
/// larger text and what iOS looks like next year.
enum AppTheme {
    static let accent = Design.Color.accent.color
    static let onAccent = Design.Color.onAccent.color
}

extension Animation {
    /// As the glass on the keyboard moves.
    static let app = Animation.spring(duration: 0.45, bounce: 0.08) // not in shared/design: a test on the iPhone first
}

extension View {
    /// The one button that matters on a page.
    func mainButton() -> some View {
        fontWeight(.semibold)
            .foregroundStyle(AppTheme.onAccent)
            .buttonStyle(.glassProminent)
            .buttonSizing(.flexible)
            .controlSize(.extraLarge)
            .tint(AppTheme.accent)
    }

    /// Asks for the key in place, in the system's own alert.
    func asksForKey(_ isAsking: Binding<Bool>, _ model: AppModel) -> some View { modifier(KeyAlert(isAsking: isAsking, model: model)) }
}

private struct KeyAlert: ViewModifier {
    @Binding var isAsking: Bool
    let model: AppModel
    @State private var key = ""

    func body(content: Content) -> some View {
        content.alert(Strings.KeyEntry.title, isPresented: $isAsking) { buttons } message: { Text(Strings.KeyEntry.about) }
            .onChange(of: isAsking) { if isAsking { model.forgetKeyMessage() } }
    }

    @ViewBuilder private var buttons: some View {
        SecureField(Strings.KeyEntry.example, text: $key)
            .textContentType(.password)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
        Button(role: .cancel) { key = "" }
        Button(Strings.KeyEntry.save) {
            model.saveKey(key)
            key = ""
        }
        .disabled(key.allSatisfy(\.isWhitespace))
    }
}

/// Deletes something, in a menu or behind a swipe. Its picture is as red as its words: alone it would take the app's colour.
struct DeleteButton: View {
    let title: String
    let action: () -> Void

    var body: some View { Button(title, line: .trash2, role: .destructive) { action() }.tint(.red) } // not in shared/design: as iOS shows it
}

extension Date {
    private static let words: DateFormatter = {
        let format = DateFormatter()
        format.dateStyle = .long
        format.timeStyle = .short
        format.doesRelativeDateFormatting = true
        return format
    }()

    /// Today at 14:02, 24 December 2026 at 9:15: in the phone's language.
    @MainActor var inWords: String { Self.words.string(from: self) }
}
