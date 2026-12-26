import DictationCore
import UIKit

/// The emoji panel: replaces the keys (the strip and its mic stay). Laid out like Apple's:
///
/// ```
///  Smileys & People
///  😀 😁 😂 …  four rows, scrolling sideways through recents and every category
///  ABC  📋 🔍 🕘 ☺ 🐾 🍴 ⚽ 🚗 💡 ♥ ⚑  ⌫
/// ```
/// Tap to type; hold an emoji that has skin tones to pick one (remembered for that emoji).
/// Created when opened and dropped when closed, and drawn by `EmojiRenderer`, to stay inside the keyboard's
/// tight memory allowance.
final class EmojiPanelView: UIView {
    private struct Section {
        let title: String
        let symbol: String
        let emoji: [String]
    }

    private static let rows = Int(Design.Size.emojiRows)
    private static let titleHeight = Design.Size.emojiTitle
    private static let barHeight = Design.Size.emojiBar
    private static let sideInset = Design.Size.emojiInset

    private let model: KeyboardModel
    private let renderer: EmojiRenderer
    /// Fixed while open: recents would otherwise jump around under the finger.
    private let sections: [Section]
    private let recentsCount: Int
    private let titleLabel = UILabel()
    private let layout = UICollectionViewFlowLayout()
    private let collection: UICollectionView
    private let lettersButton = UIButton(type: .custom)
    /// Search and the clipboard. Neither is there while a copied text is edited: search needs the place of its field.
    private var otherButtons: [UIButton] = []
    private let deleteButton = RepeatDeleteButton()
    private var categoryButtons: [UIButton] = []
    private var currentSection = -1
    private var tonePicker: EmojiTonePicker?

    init(model: KeyboardModel) {
        self.model = model
        renderer = EmojiRenderer(pointSize: Design.Size.emojiText, scale: UITraitCollection.current.displayScale > 0
            ? UITraitCollection.current.displayScale : 3)
        let recents = model.emojiHistory.recents
        recentsCount = recents.count
        sections = (recents.isEmpty ? [] : [Section(title: Strings.Emoji.recent, symbol: "clock", emoji: recents)])
            + EmojiCategory.allCases.map { Section(title: $0.title, symbol: Self.symbol($0), emoji: $0.emoji) }
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        backgroundColor = KeyboardTheme.background

        titleLabel.font = .systemFont(ofSize: Design.Size.emojiTitleText, weight: .semibold)
        titleLabel.textColor = KeyboardTheme.secondaryText
        titleLabel.accessibilityTraits = .header
        addSubview(titleLabel)

        collection.backgroundColor = .clear
        collection.keepsEdgesClear()
        collection.showsHorizontalScrollIndicator = false
        collection.delaysContentTouches = false
        collection.register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.reuseID)
        collection.dataSource = self
        collection.delegate = self
        addSubview(collection)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = Design.Time.emojiHold
        collection.addGestureRecognizer(hold)

        lettersButton.setTitle("ABC", for: .normal)
        lettersButton.titleLabel?.font = KeyboardTheme.specialFont
        lettersButton.setTitleColor(KeyboardTheme.text, for: .normal)
        lettersButton.accessibilityLabel = Strings.Key.letters
        lettersButton.addAction(UIAction { [weak self] _ in
            self?.model.keyFeedback(click: true)
            self?.model.showLetters()
        }, for: .touchUpInside)
        addSubview(lettersButton)

        if model.offersSearch {
            addButton("magnifyingglass", label: Strings.Emoji.search) { $0.searchEmoji() }
            if model.hasClipboard { addButton("clipboard", label: Strings.Clipboard.title) { $0.openClipboard() } }
        }

        for (i, section) in sections.enumerated() {
            let button = UIButton(type: .custom)
            button.setImage(UIImage(systemName: section.symbol,
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: Design.Size.emojiBarSymbol, weight: .medium)),
                            for: .normal)
            button.accessibilityLabel = section.title
            button.addAction(UIAction { [weak self] _ in
                self?.model.keyFeedback()
                self?.jump(to: i)
            }, for: .touchUpInside)
            categoryButtons.append(button)
            addSubview(button)
        }

        deleteButton.onPress = { [weak model] in
            model?.keyFeedback(click: true)
            model?.backspacePressBegan()
        }
        deleteButton.onRelease = { [weak model] in model?.backspacePressEnded() }
        addSubview(deleteButton)
        select(0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func addButton(_ symbol: String, label: String, action: @escaping (KeyboardModel) -> Void) {
        let button = UIButton(type: .custom)
        button.setImage(UIImage(systemName: symbol,
                                withConfiguration: UIImage.SymbolConfiguration(pointSize: Design.Size.emojiBarSymbol, weight: .medium)),
                        for: .normal)
        button.tintColor = KeyboardTheme.text
        button.accessibilityLabel = label
        button.addAction(UIAction { [weak model] _ in
            guard let model else { return }
            model.keyFeedback(click: true)
            action(model)
        }, for: .touchUpInside)
        otherButtons.append(button)
        addSubview(button)
    }

    private static func symbol(_ category: EmojiCategory) -> String {
        switch category {
        case .people: "face.smiling"
        case .nature: "pawprint"
        case .food: "fork.knife"
        case .activity: "soccerball"
        case .travel: "car"
        case .objects: "lightbulb"
        case .symbols: "heart"
        case .flags: "flag"
        }
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        guard w > 0, h > Self.titleHeight + Self.barHeight else { return }
        titleLabel.frame = CGRect(x: 14, y: 0, width: w - 28, height: Self.titleHeight)
        let frame = CGRect(x: 0, y: Self.titleHeight, width: w, height: h - Self.titleHeight - Self.barHeight)
        // A fraction of a column shows at the edge, hinting that it scrolls.
        let item = CGSize(width: ((w - Self.sideInset) / Design.Size.emojiColumns).rounded(.down),
                          height: (frame.height / CGFloat(Self.rows)).rounded(.down))
        if layout.itemSize != item || collection.frame != frame {
            layout.itemSize = item
            collection.frame = frame
        }
        let barY = h - Self.barHeight
        let inset = KeyboardTheme.keysInset // ABC sits exactly where the 123 key was
        let side = 2 * inset + (w - 2 * inset) / 10 * (Key.page(0, label: "").fixedUnits ?? 1)
        lettersButton.frame = CGRect(x: 0, y: barY, width: side, height: Self.barHeight)
        deleteButton.frame = CGRect(x: w - side, y: barY, width: side, height: Self.barHeight)
        let buttons = otherButtons + categoryButtons
        let slot = (w - 2 * side) / CGFloat(buttons.count)
        for (i, button) in buttons.enumerated() {
            button.frame = CGRect(x: side + CGFloat(i) * slot, y: barY, width: slot, height: Self.barHeight)
        }
    }

    private func jump(to section: Int) {
        dismissTonePicker()
        collection.layoutIfNeeded()
        guard let first = layout.layoutAttributesForItem(at: IndexPath(item: 0, section: section)) else { return }
        let maxX = max(0, layout.collectionViewContentSize.width - collection.bounds.width)
        collection.setContentOffset(CGPoint(x: min(maxX, max(0, first.frame.minX - Self.sideInset)), y: 0), animated: false)
        select(section)
    }

    private func select(_ section: Int) {
        guard section != currentSection else { return }
        currentSection = section
        titleLabel.text = sections[section].title
        for (i, button) in categoryButtons.enumerated() {
            button.tintColor = i == section ? KeyboardTheme.text : KeyboardTheme.secondaryText.withAlphaComponent(0.7)
            button.accessibilityTraits = i == section ? [.button, .selected] : .button
        }
    }

    // MARK: - Emoji

    private func isRecent(_ path: IndexPath) -> Bool { recentsCount > 0 && path.section == 0 }

    /// Recents show exactly what was typed; the categories show each emoji in its remembered tone.
    private func shown(at path: IndexPath) -> String {
        let emoji = sections[path.section].emoji[path.item]
        return isRecent(path) ? emoji : model.emojiHistory.preferred(emoji)
    }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard let path = collection.indexPathForItem(at: gesture.location(in: collection)), !isRecent(path),
                  let cell = collection.cellForItem(at: path) else { return }
            let base = sections[path.section].emoji[path.item]
            guard EmojiTone.isSupported(by: base) else { return }
            model.keyFeedback()
            showTonePicker(for: base, at: path, over: cell.convert(cell.bounds, to: self))
        case .changed:
            tonePicker?.track(gesture.location(in: self))
        case .ended:
            // Slid onto a tone and let go: picked. Let go without sliding: it stays open for a tap.
            tonePicker?.finishTracking()
        default:
            break
        }
    }

    private func showTonePicker(for base: String, at path: IndexPath, over cell: CGRect) {
        dismissTonePicker()
        let options: [EmojiTone?] = [nil] + EmojiTone.allCases
        let picker = EmojiTonePicker(options: options.map { $0?.apply(to: base) ?? base }, renderer: renderer, cell: cell)
        picker.frame = bounds
        picker.onPick = { [weak self] i in
            guard let self else { return }
            self.dismissTonePicker()
            self.model.keyFeedback(click: true)
            self.model.insertEmoji(base, tone: options[i])
            self.collection.reloadItems(at: [path])
        }
        picker.onDismiss = { [weak self] in self?.dismissTonePicker() }
        addSubview(picker)
        picker.layoutIfNeeded()
        tonePicker = picker
    }

    private func dismissTonePicker() {
        tonePicker?.removeFromSuperview()
        tonePicker = nil
    }
}

extension EmojiPanelView: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].emoji.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: EmojiCell.reuseID, for: path)
        let emoji = shown(at: path)
        (cell as? EmojiCell)?.show(emoji, image: renderer.image(emoji))
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                        insetForSectionAt section: Int) -> UIEdgeInsets {
        UIEdgeInsets(top: 0, left: Self.sideInset, bottom: 0, right: Self.sideInset + 8)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        collectionView.deselectItem(at: path, animated: false)
        model.keyFeedback(click: true)
        model.insertEmoji(shown(at: path))
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // The category under the left part of the panel; between two sections, keep the last one.
        let point = CGPoint(x: scrollView.contentOffset.x + layout.itemSize.width, y: layout.itemSize.height / 2)
        if let path = collection.indexPathForItem(at: point) { select(path.section) }
    }
}

/// One emoji, in the panel and in the search results.
final class EmojiCell: UICollectionViewCell {
    static let reuseID = "emoji"
    private let imageView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .center
        imageView.frame = contentView.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(imageView)
        contentView.layer.cornerRadius = 8
        contentView.layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ emoji: String, image: UIImage) {
        imageView.image = image
        accessibilityLabel = emoji
    }

    override var isHighlighted: Bool {
        didSet { contentView.backgroundColor = isHighlighted ? KeyboardTheme.characterKeyPressed : .clear }
    }
}

/// ⌫ with the keyboard's repeat: deletes on press, then keeps going while held.
private final class RepeatDeleteButton: UIButton {
    var onPress: () -> Void = {}
    var onRelease: () -> Void = {}

    init() {
        super.init(frame: .zero)
        setImage(UIImage(systemName: "delete.left", withConfiguration: KeyboardTheme.symbolConfiguration), for: .normal)
        tintColor = KeyboardTheme.text
        accessibilityLabel = Strings.Key.delete
        addAction(UIAction { [weak self] _ in self?.onPress() }, for: .touchDown)
        addAction(UIAction { [weak self] _ in self?.onRelease() },
                  for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func accessibilityActivate() -> Bool {
        onPress()
        onRelease()
        return true
    }
}

/// The six tones of one emoji in a bubble by its cell. Covers the panel, so a tap anywhere else closes it.
private final class EmojiTonePicker: UIView {
    var onPick: (Int) -> Void = { _ in }
    var onDismiss: () -> Void = {}

    private static let optionSize = CGSize(width: 46, height: 48)
    private let cell: CGRect
    private let bubble = UIView()
    private var optionViews: [UIImageView] = []
    private var highlighted: Int?

    init(options: [String], renderer: EmojiRenderer, cell: CGRect) {
        self.cell = cell
        super.init(frame: .zero)
        accessibilityViewIsModal = true
        bubble.backgroundColor = KeyboardTheme.popup
        bubble.layer.cornerRadius = 12
        bubble.layer.cornerCurve = .continuous
        bubble.layer.shadowColor = UIColor.black.cgColor
        bubble.layer.shadowOpacity = 0.3
        bubble.layer.shadowRadius = 8
        bubble.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(bubble)
        for option in options {
            let view = UIImageView(image: renderer.image(option))
            view.contentMode = .center
            view.layer.cornerRadius = 9
            view.clipsToBounds = true
            view.isAccessibilityElement = true
            view.accessibilityLabel = option
            view.accessibilityTraits = .button
            bubble.addSubview(view)
            optionViews.append(view)
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = CGSize(width: Self.optionSize.width * CGFloat(optionViews.count) + 8, height: Self.optionSize.height + 8)
        let x = min(max(4, cell.midX - size.width / 2), max(4, bounds.width - size.width - 4))
        // Above the emoji; below it on the top rows, where there's no room.
        let y = cell.minY - size.height - 2 >= 0 ? cell.minY - size.height - 2 : cell.maxY + 2
        bubble.frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
        for (i, view) in optionViews.enumerated() {
            view.frame = CGRect(x: 4 + CGFloat(i) * Self.optionSize.width, y: 4,
                                 width: Self.optionSize.width, height: Self.optionSize.height)
        }
    }

    private func option(at point: CGPoint) -> Int? {
        let p = convert(point, to: bubble)
        // Forgiving above and below: the finger hides the bubble.
        return optionViews.firstIndex { $0.frame.insetBy(dx: 0, dy: -14).contains(p) }
    }

    func track(_ point: CGPoint) {
        highlighted = option(at: point)
        for (i, view) in optionViews.enumerated() {
            view.backgroundColor = i == highlighted ? KeyboardTheme.secondaryText.withAlphaComponent(0.35) : .clear
        }
    }

    func finishTracking() {
        if let highlighted { onPick(highlighted) }
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        if let i = option(at: gesture.location(in: self)) { onPick(i) } else { onDismiss() }
    }

    override func accessibilityPerformEscape() -> Bool {
        onDismiss()
        return true
    }
}
