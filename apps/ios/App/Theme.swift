import DictationCore
import SwiftUI
import UIKit

/// "Black & White" for the app, from `Design`, generated from `shared/design`.
enum AppTheme {
    static let background = Design.Color.background.color
    static let card = Design.Color.card.color
    static let accent = Design.Color.accent.color
    static let switchOn = Design.Color.switchOn.color

    /// UIKit chrome SwiftUI doesn't style: New York serif navigation titles and the segmented control.
    @MainActor static func configureAppearance() {
        let ink = Design.Color.text.uiColor
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: serif(size: 34, weight: .semibold), .foregroundColor: ink]
        bar.titleTextAttributes = [.font: serif(size: 17, weight: .semibold), .foregroundColor: ink]
        let segmented = UISegmentedControl.appearance()
        segmented.selectedSegmentTintColor = Design.Color.accent.uiColor
        segmented.setTitleTextAttributes([.foregroundColor: Design.Color.onAccent.uiColor], for: .selected)
    }

    private static func serif(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let system = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = system.fontDescriptor.withDesign(.serif) else { return system }
        return UIFont(descriptor: descriptor, size: size)
    }
}

extension View {
    /// A List/Form screen on the themed background.
    func themedBackground() -> some View {
        scrollContentBackground(.hidden).background(AppTheme.background)
    }

    /// Rows drawn as cards in the character-key color; apply to a Section or row.
    func themedCard() -> some View { listRowBackground(AppTheme.card) }
}
