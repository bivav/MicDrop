import CoreGraphics

/// One key on the keyboard.
public enum Key: Hashable, Sendable {
    case character(String)
    case shift
    case backspace
    /// Switches to a page (0 letters, 1 symbols, 2 more symbols); `label` is what the key shows.
    case page(Int, label: String)
    case globe
    /// Opens the emoji panel.
    case emoji
    case space
    /// The full stop beside space on the letters page.
    case period
    case returnKey
}

/// The three keyboard pages of `shared/design/layouts.json`, five rows each like SwiftKey (number row on top), so every
/// page's keys are the same size.
public enum Layouts {
    private static let names = ["letters", "symbols", "moreSymbols"]
    private static let pages = [Design.Layout.letters, Design.Layout.symbols, Design.Layout.moreSymbols]
        .map { $0.map { $0.map(key) } }

    public static func rows(page: Int) -> [[Key]] { pages.indices.contains(page) ? pages[page] : pages[0] }

    private static func key(_ name: String) -> Key {
        if name.hasPrefix("=") { return .character(String(name.dropFirst())) }
        switch name {
        case "shift": return .shift
        case "backspace": return .backspace
        case "globe": return .globe
        case "emoji": return .emoji
        case "space": return .space
        case "period": return .period
        case "return": return .returnKey
        default:
            let parts = name.split(separator: ":", maxSplits: 2).map(String.init) // page:symbols:123
            guard parts.count == 3, parts[0] == "page", let page = names.firstIndex(of: parts[1]) else {
                preconditionFailure("no such key: \(name)")
            }
            return .page(page, label: parts[2])
        }
    }
}

extension Key {
    /// Shift and backspace act on press and while held; every other key commits when its touch lifts.
    public var isHeld: Bool { self == .shift || self == .backspace }

    /// Width in keyboard units (a tenth of the width) for function keys; nil shares what's left equally.
    public var fixedUnits: CGFloat? {
        switch self {
        case .shift: Design.Layout.widths["shift"]
        case .backspace: Design.Layout.widths["backspace"]
        case .page: Design.Layout.widths["page"]
        case .globe: Design.Layout.widths["globe"]
        case .emoji: Design.Layout.widths["emoji"]
        case .period: Design.Layout.widths["period"]
        case .returnKey: Design.Layout.widths["return"]
        case .character, .space: nil
        }
    }
}

extension Layouts {
    /// Key rects for one page laid out in `size` (rows of equal height; gaps split evenly around each key).
    /// The a–l row is inset by half a key on each side, like the system keyboard. Emoji search leaves out the top row.
    public static func frames(rows: [[Key]], page: Int, in size: CGSize, hGap: CGFloat, vGap: CGFloat) -> [CGRect] {
        guard !rows.isEmpty, size.width > 0 else { return [] }
        let unit = size.width / 10
        let rowHeight = size.height / CGFloat(rows.count)
        let leftOut = Self.rows(page: page).count - rows.count
        let insetRows = names.indices.contains(page) ? Design.Layout.insetRows[names[page]] ?? [] : []
        var frames: [CGRect] = []
        for (r, row) in rows.enumerated() {
            let inset = insetRows.contains(r + leftOut) ? unit / 2 : 0
            let available = size.width - 2 * inset
            let fixed = row.compactMap(\.fixedUnits).reduce(0, +) * unit
            let flexibleCount = CGFloat(row.filter { $0.fixedUnits == nil }.count)
            let flexible = flexibleCount > 0 ? max(0, available - fixed) / flexibleCount : 0
            var x = inset
            let y = CGFloat(r) * rowHeight
            for key in row {
                let width = key.fixedUnits.map { $0 * unit } ?? flexible
                let cell = CGRect(x: x, y: y, width: width, height: rowHeight)
                frames.append(cell.insetBy(dx: hGap / 2, dy: vGap / 2))
                x += width
            }
        }
        return frames
    }
}
