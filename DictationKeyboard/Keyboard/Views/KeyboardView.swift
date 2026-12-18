import SwiftUI

/// The whole keyboard: mic strip on top, then the rows of the current page.
struct KeyboardView: View {
    let model: KeyboardModel
    @Environment(\.colorScheme) private var systemScheme

    static let stripHeight: CGFloat = 44
    static let rowHeight: CGFloat = 54
    static let totalHeight: CGFloat = stripHeight + 4 * rowHeight

    var body: some View {
        let scheme: ColorScheme = switch model.appearanceIsDark {
        case true?: .dark
        case false?: .light
        case nil: systemScheme
        }
        GeometryReader { geometry in
            let unit = (geometry.size.width - 6) / 10
            VStack(spacing: 0) {
                MicStripView(model: model)
                    .frame(height: Self.stripHeight)
                ForEach(Array(Layouts.rows(page: model.page).enumerated()), id: \.offset) { index, row in
                    KeyRow(keys: visibleKeys(row), unit: unit, inset: inset(row: index, count: row.count, unit: unit), model: model)
                        .frame(height: Self.rowHeight)
                }
            }
            .padding(.horizontal, 3)
        }
        .frame(height: Self.totalHeight)
        .environment(\.colorScheme, scheme)
    }

    private func visibleKeys(_ row: [Key]) -> [Key] {
        model.showsGlobe ? row : row.filter { $0 != .globe }
    }

    /// The letters page's middle row (9 keys) is inset by half a key on each side, like the system keyboard.
    private func inset(row: Int, count: Int, unit: CGFloat) -> CGFloat {
        model.page == 0 && row == 1 && count == 9 ? unit / 2 : 0
    }
}

private struct KeyRow: View {
    let keys: [Key]
    let unit: CGFloat
    let inset: CGFloat
    let model: KeyboardModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                if let width = fixedWidth(key) {
                    KeyView(key: key, model: model).frame(width: width)
                } else {
                    KeyView(key: key, model: model).frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, inset)
    }

    /// Function keys have fixed widths; characters and space share whatever is left.
    private func fixedWidth(_ key: Key) -> CGFloat? {
        switch key {
        case .shift, .backspace: unit * 1.4
        case .page, .globe: unit * 1.25
        case .returnKey: unit * 2.25
        case .character, .space: nil
        }
    }
}
