import DictationCore
import XCTest

/// Only what is chosen is filled. How the icons are drawn: `LineIconTests`.
@MainActor
final class IconTests: XCTestCase {
    private func model() -> KeyboardModel { KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil) }

    private func all<View: UIView>(_ kind: View.Type, in view: UIView) -> [View] {
        view.subviews.flatMap { ($0 as? View).map { [$0] } ?? [] + all(kind, in: $0) }
    }

    func testOnlyTheGroupOfEmojisThatIsOpenIsFilled() throws {
        let panel = EmojiPanelView(model: model())
        panel.frame = CGRect(x: 0, y: 0, width: 393, height: KeyboardTheme.totalHeight)
        panel.layoutIfNeeded()
        let icons: [String: LineIcon] = [Strings.Emoji.recent: .clock, EmojiCategory.people.title: .smile, EmojiCategory.nature.title: .pawPrint,
                                         EmojiCategory.food.title: .utensils, EmojiCategory.activity.title: .volleyball, EmojiCategory.travel.title: .car,
                                         EmojiCategory.objects.title: .lightbulb, EmojiCategory.symbols.title: .heart, EmojiCategory.flags.title: .flag]
        let groups = all(UIButton.self, in: panel).filter { icons[$0.accessibilityLabel ?? ""] != nil }
        XCTAssertGreaterThanOrEqual(groups.count, 8)
        for open in groups {
            open.sendActions(for: .touchUpInside)
            for group in groups {
                let icon = try XCTUnwrap(icons[group.accessibilityLabel ?? ""])
                XCTAssertEqual(group.accessibilityTraits.contains(.selected), group === open)
                XCTAssertEqual(group.image(for: .normal)?.pngData(), icon.image(isChosen: group === open)?.pngData(), "\(icon)")
            }
        }
    }

    func testShiftIsOnlyFilledWhileItIsOn() {
        let key = KeyCapView()
        func shown(_ icon: LineIcon, isOn: Bool) -> Data? {
            key.configure(key: .shift, face: KeyFace(icon: icon, isSelected: isOn))
            return all(UIImageView.self, in: key).first?.image?.pngData()
        }
        XCTAssertEqual(shown(.arrowBigUp, isOn: false), LineIcon.arrowBigUp.image(size: Design.Size.iconKey)?.pngData())
        XCTAssertEqual(shown(.arrowBigUp, isOn: true), LineIcon.arrowBigUp.image(size: Design.Size.iconKey, isChosen: true)?.pngData())
        XCTAssertEqual(shown(.arrowBigUpDash, isOn: true), LineIcon.arrowBigUpDash.image(size: Design.Size.iconKey, isChosen: true)?.pngData())
    }
}
