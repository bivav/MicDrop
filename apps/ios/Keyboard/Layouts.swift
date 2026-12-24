import CoreGraphics

/// One key on the keyboard.
enum Key: Hashable {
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

/// The three keyboard pages, five rows each like SwiftKey (number row on top), so every page's keys are the
/// same size. The bottom row is shared; the letters page adds a full stop beside space.
enum Layouts {
    static func rows(page: Int) -> [[Key]] {
        switch page {
        case 1: symbols + [bottomRow(pageKey: .page(0, label: "ABC"), period: false)]
        case 2: moreSymbols + [bottomRow(pageKey: .page(0, label: "ABC"), period: false)]
        default: letters + [bottomRow(pageKey: .page(1, label: "123"), period: true)]
        }
    }

    private static func chars(_ s: String) -> [Key] { s.map { .character(String($0)) } }

    private static let letters: [[Key]] = [
        chars("1234567890"),
        chars("qwertyuiop"),
        chars("asdfghjkl"),
        [.shift] + chars("zxcvbnm") + [.backspace],
    ]

    private static let symbols: [[Key]] = [
        chars("1234567890"),
        chars("[]{}#%^*+="),
        chars("-/:;()$&@\""),
        [.page(2, label: "#+=")] + chars(".,?!'") + [.backspace],
    ]

    private static let moreSymbols: [[Key]] = [
        chars("1234567890"),
        chars("_\\|~<>€£¥•"),
        chars("`°§©®™¢±…·"),
        [.page(1, label: "123")] + chars(".,?!'") + [.backspace],
    ]

    private static func bottomRow(pageKey: Key, period: Bool) -> [Key] {
        period ? [pageKey, .globe, .emoji, .space, .period, .returnKey] : [pageKey, .globe, .emoji, .space, .returnKey]
    }
}

extension Key {
    /// Shift and backspace act on press and while held; every other key commits when its touch lifts.
    var isHeld: Bool { self == .shift || self == .backspace }

    /// Width in keyboard units (a tenth of the width) for function keys; nil shares what's left equally.
    var fixedUnits: CGFloat? {
        switch self {
        case .shift, .backspace: 1.5 // leaves z–m exactly one key wide, like the rows above
        case .page, .globe, .emoji: 1.25
        case .period: 1
        case .returnKey: 1.5 // an icon now, not a word
        case .character, .space: nil
        }
    }
}

extension Layouts {
    /// Key rects for one page laid out in `size` (rows of equal height; gaps split evenly around each key).
    /// The letters page's 9-key row (a–l) is inset by half a key on each side, like the system keyboard.
    static func frames(rows: [[Key]], page: Int, in size: CGSize, hGap: CGFloat, vGap: CGFloat) -> [CGRect] {
        guard !rows.isEmpty, size.width > 0 else { return [] }
        let unit = size.width / 10
        let rowHeight = size.height / CGFloat(rows.count)
        var frames: [CGRect] = []
        for (r, row) in rows.enumerated() {
            // Only the a–l row (all letters); shift + z–m + ⌫ is also 9 keys but sits edge to edge.
            let inset = page == 0 && row.count == 9 && row.allSatisfy({ if case .character = $0 { true } else { false } })
                ? unit / 2 : 0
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
