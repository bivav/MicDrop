import Foundation

/// One key on the keyboard.
enum Key: Hashable {
    case character(String)
    case shift
    case backspace
    /// Switches to a page (0 letters, 1 symbols, 2 more symbols); `label` is what the key shows.
    case page(Int, label: String)
    case globe
    case space
    case returnKey
}

/// The three keyboard pages. Each page is a list of rows; the bottom row is shared.
enum Layouts {
    static func rows(page: Int) -> [[Key]] {
        switch page {
        case 1: symbols + [bottomRow(pageKey: .page(0, label: "ABC"))]
        case 2: moreSymbols + [bottomRow(pageKey: .page(0, label: "ABC"))]
        default: letters + [bottomRow(pageKey: .page(1, label: "123"))]
        }
    }

    private static func chars(_ s: String) -> [Key] { s.map { .character(String($0)) } }

    private static let letters: [[Key]] = [
        chars("qwertyuiop"),
        chars("asdfghjkl"),
        [.shift] + chars("zxcvbnm") + [.backspace],
    ]

    private static let symbols: [[Key]] = [
        chars("1234567890"),
        chars("-/:;()$&@\""),
        [.page(2, label: "#+=")] + chars(".,?!'") + [.backspace],
    ]

    private static let moreSymbols: [[Key]] = [
        chars("[]{}#%^*+="),
        chars("_\\|~<>€£¥•"),
        [.page(1, label: "123")] + chars(".,?!'") + [.backspace],
    ]

    private static func bottomRow(pageKey: Key) -> [Key] {
        [pageKey, .globe, .space, .returnKey]
    }
}
