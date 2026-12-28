import DictationCore
import SwiftUI
import UIKit

/// iOS's own menu with the languages to always write in, as in Settings, with iOS's own tick. The last row behind the three dots
/// opens it. iOS makes a menu only as tall as there is room below what it comes from, and below that row is none. So it comes from
/// here: nothing to see or touch, where the dots are.
final class LanguageButton: UIButton {
    private var onEnd: (() -> Void)?

    /// VoiceOver has the row.
    override var isAccessibilityElement: Bool { get { false } set {} }

    static func name(of language: WritingLanguage?) -> String { language?.title ?? Strings.Settings.spokenLanguage }

    /// No line below the first, as Settings has it: then the last one there is room for is cut, and shows that there are more.
    static func menu(chosen: WritingLanguage?, onPick: @escaping (WritingLanguage?) -> Void) -> UIMenu {
        UIMenu(options: .singleSelection, children: ([nil] + WritingLanguage.allCases).map { language in
            UIAction(title: name(of: language), state: language == chosen ? .on : .off) { _ in onPick(language) }
        })
    }

    /// `onEnd`: it is closing, with or without a choice.
    func open(chosen: WritingLanguage?, onPick: @escaping (WritingLanguage?) -> Void, onEnd: @escaping () -> Void) {
        self.onEnd = onEnd
        menu = Self.menu(chosen: chosen, onPick: onPick)
        showsMenuAsPrimaryAction = true
        preferredMenuElementOrder = .fixed
        performPrimaryAction()
    }

    func close() { contextMenuInteraction?.dismissMenu() }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        onEnd?()
        onEnd = nil
    }
}

/// A view that is there already, in SwiftUI.
struct Placed: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ view: UIView, context: Context) {}
}
