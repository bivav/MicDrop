import DictationCore
import SwiftUI
import UIKit

/// What a copied text is, which decides how its card looks. Only looked at, never opened or loaded.
enum ClipKind: Equatable {
    case text
    /// A few words or a number: large.
    case short
    case link(site: String, rest: String)
    case email, phone
    case color(UInt32)

    static func of(_ text: String) -> ClipKind {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(where: \.isNewline) else { return .text }
        if !text.contains(" ") {
            if let link = link(text) { return link }
            if text.wholeMatch(of: /[^\s@]+@[^\s@]+\.[^\s@]+/) != nil { return .email }
            if let hex = text.wholeMatch(of: /#([0-9A-Fa-f]{6})/), let color = UInt32(hex.1, radix: 16) { return .color(color) }
        }
        if text.wholeMatch(of: /\+?[0-9][0-9 ()\-.]*/) != nil {
            let digits = text.filter(\.isNumber).count
            if digits <= 15, digits >= (text.hasPrefix("+") ? 7 : 9) { return .phone } // fewer may be a date or an order
        }
        return text.count <= 14 ? .short : .text
    }

    private static func link(_ text: String) -> ClipKind? {
        let whole = text.lowercased().hasPrefix("www.") ? "https://" + text : text
        guard let link = URLComponents(string: whole), let scheme = link.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = link.host, host.contains(".") else { return nil }
        let rest = whole.dropFirst(scheme.count + 3 + (link.port.map { "\($0)".count + 1 } ?? 0) + host.count)
        return .link(site: host.lowercased().hasPrefix("www.") ? String(host.dropFirst(4)) : host, rest: rest == "/" ? "" : String(rest))
    }

    var icon: LineIcon? {
        switch self {
        case .link: .link
        case .email: .mail
        case .phone: .phone
        case .text, .short, .color: nil
        }
    }
}

/// One copied text: a card as high as its text, in the fill of a key. Glass is for what lies over it.
struct ClipCard: View {
    static let corner = Design.Size.clipCorner, gap = Design.Size.clipCardGap
    private static let side = Design.Size.clipCardSide, above = Design.Size.clipCardAbove, lowest = Design.Size.clipCardLowest
    private static let lines = Int(Design.Size.clipCardLines), sign = Design.Size.clipCardSign, star = Design.Size.clipCardStar
    private static let font = UIFont.systemFont(ofSize: Design.Size.clipCardText), large = UIFont.systemFont(ofSize: Design.Size.clipCardLarge, weight: .semibold)
    private static let strong = UIFont.systemFont(ofSize: Design.Size.clipCardText, weight: .semibold), small = UIFont.systemFont(ofSize: Design.Size.clipCardSmall)

    let item: Clips.Item
    var isPressed = false
    @Environment(\.colorScheme) private var scheme

    static func height(of item: Clips.Item, width: CGFloat) -> CGFloat {
        let words: CGFloat = switch ClipKind.of(item.start) {
        case .text:
            min(CGFloat(lines) * font.lineHeight, (item.start as NSString).boundingRect(
                with: CGSize(width: width - 2 * side - (item.isFavourite ? star : 0), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil).height)
        case .short: large.lineHeight
        case .link(_, let rest): strong.lineHeight + (rest.isEmpty ? 0 : small.lineHeight + 1)
        case .email, .phone, .color: strong.lineHeight
        }
        return max(lowest, (words + 2 * above).rounded(.up))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            words.frame(maxWidth: .infinity, alignment: .leading)
            if item.isFavourite {
                Image(line: .star, size: Design.Size.iconSmall, isChosen: true)
                    .besideText()
                    .foregroundStyle(Color.keyboardText)
                    .frame(width: Self.star, alignment: .trailing)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .foregroundStyle(Color.keyboardText)
        .padding(.horizontal, Self.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isPressed ? Color(uiColor: KeyboardTheme.characterKeyPressed) : .keyboardKey, in: shape)
        .overlay { // light from above, as on the glass // not in shared/design: only the iPhone has it
            shape.strokeBorder(LinearGradient(colors: scheme == .dark ? [.white.opacity(0.2), .white.opacity(0.04)] : [.white, .white.opacity(0.3)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 0.7)
        }
        .givesIn(isPressed, to: 0.95)
        .accessibilityElement()
        .accessibilityLabel(item.start)
        .accessibilityValue(item.isFavourite ? Strings.Clipboard.favourite : "")
        .accessibilityHint(Strings.Clipboard.typeHint)
        .accessibilityAddTraits(.isKeyboardKey)
    }

    @ViewBuilder private var words: some View {
        let kind = ClipKind.of(item.start)
        switch kind {
        case .text:
            Text(item.start).font(Font(Self.font)).lineLimit(Self.lines)
        case .short:
            Text(item.start).font(Font(Self.large)).lineLimit(1).minimumScaleFactor(0.6)
        case .link(let site, let rest):
            signed(kind) {
                VStack(alignment: .leading, spacing: 1) { // not in shared/design: only the iPhone has it
                    Text(site).font(Font(Self.strong)).lineLimit(1)
                    if !rest.isEmpty { Text(rest).font(Font(Self.small)).foregroundStyle(Color.keyboardSecondary).lineLimit(1).truncationMode(.middle) }
                }
            }
        case .email, .phone:
            signed(kind) { Text(item.start).font(Font(Self.strong)).lineLimit(1).truncationMode(.middle) }
        case .color(let hex):
            HStack(spacing: 8) { // not in shared/design: only the iPhone has it
                Circle()
                    .fill(Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)) // not in shared/design: the copied colour itself
                    .strokeBorder(Color.keyboardText.opacity(0.15), lineWidth: 0.5)
                    .frame(width: 18, height: 18) // not in shared/design: only the iPhone has it
                Text(item.start).font(Font(Self.strong)).lineLimit(1)
            }
        }
    }

    private func signed(_ kind: ClipKind, @ViewBuilder _ words: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Group { if let icon = kind.icon { Image(line: icon, size: Design.Size.iconSmall).besideText() } }
                .foregroundStyle(Color.keyboardSecondary)
                .frame(width: Self.sign, alignment: .leading)
            words()
        }
    }
}

private extension View {
    /// An icon beside words: in the middle of their capitals.
    func besideText() -> some View { alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 } } // not in shared/design: half as high as a capital there
}

/// A card in the panel: a tap types it, and held, iOS's own menu grows out of it with what else can be done with it.
struct ClipTile: View {
    enum Choice { case type, favourite, edit, delete }

    let item: Clips.Item
    let onPick: (Choice) -> Void

    var body: some View {
        Menu {
            Button(item.isFavourite ? Strings.Clipboard.unfavourite : Strings.Clipboard.favourite,
                   line: item.isFavourite ? .starOff : .star) { onPick(.favourite) }
            Button(Strings.Clipboard.edit, line: .pencil) { onPick(.edit) }
            Button(Strings.Clipboard.delete, line: .trash2, role: .destructive) { onPick(.delete) }
                .tint(.red) // not in shared/design: as iOS shows it, the picture too
        } label: {
            Text(item.start)
        } primaryAction: {
            onPick(.type)
        }
        .menuOrder(.fixed)
        .menuStyle(.button)
        .buttonStyle(Look(item: item))
        .tint(.primary)
    }

    private struct Look: ButtonStyle {
        let item: Clips.Item
        func makeBody(configuration: Configuration) -> some View { ClipCard(item: item, isPressed: configuration.isPressed) }
    }
}
