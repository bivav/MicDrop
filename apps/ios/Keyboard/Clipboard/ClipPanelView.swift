import DictationCore
import UIKit

/// The clipboard panel: replaces the keys, all of them (the strip stays).
///
/// ```
///  Favourites
///  [ 12 Example St… ★ ] [ Thanks, I'll g… ★ ]   two columns, scrolling
///  Recent
///  [ Meeting moved to  ] [ https://exampl… ]
/// ```
/// Tap to type; hold for what can be done with one. The strip has the way back and the bin. Exists only while open, and draws only what is on the screen.
final class ClipPanelView: UIView {
    private enum Section {
        case notice(Clips.Notice)
        case items(title: String, [Clips.Item])
    }

    private static let gap = Design.Size.clipGap

    private let model: KeyboardModel
    private var clips: Clips { model.clips }
    private var sections: [Section] = []
    private let layout = UICollectionViewFlowLayout()
    private let collection: UICollectionView
    private let emptyLabel = UILabel()
    /// In the middle while there is nothing else to show.
    private var notice: ClipNoticeView?
    /// What can be done with one, or whether to clear.
    private var bubble: ClipBubble?

    init(model: KeyboardModel) {
        self.model = model
        layout.minimumLineSpacing = Self.gap
        layout.minimumInteritemSpacing = Self.gap
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        backgroundColor = KeyboardTheme.background

        collection.backgroundColor = .clear
        collection.contentInsetAdjustmentBehavior = .never
        collection.alwaysBounceVertical = true
        collection.delaysContentTouches = false
        collection.register(ClipCell.self, forCellWithReuseIdentifier: ClipCell.reuseID)
        collection.register(ClipNoticeCell.self, forCellWithReuseIdentifier: ClipNoticeCell.reuseID)
        collection.register(ClipHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                            withReuseIdentifier: ClipHeader.reuseID)
        collection.dataSource = self
        collection.delegate = self
        addSubview(collection)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = Design.Time.clipHold
        collection.addGestureRecognizer(hold)

        emptyLabel.text = Strings.Clipboard.empty
        emptyLabel.font = .systemFont(ofSize: Design.Size.clipText)
        emptyLabel.textColor = KeyboardTheme.secondaryText
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        addSubview(emptyLabel)

        clips.onChange = { [weak self] in self?.reload() }
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Content

    private func reload() {
        closeBubble()
        notice?.removeFromSuperview()
        notice = nil
        let shown = clips.shown
        let items: [Section] = [(Strings.Clipboard.favourites, shown?.favourites ?? []), (Strings.Clipboard.recent, shown?.recent ?? [])]
            .filter { !$0.1.isEmpty }.map { .items(title: $0.0, $0.1) }
        sections = items
        if let why = clips.notice {
            if !items.isEmpty {
                sections.insert(.notice(why), at: 0)
            } else if shown != nil || why != .notAllowed {
                let view = ClipNoticeView()
                view.show(why) { [weak self] in self?.turnOn() }
                insertSubview(view, aboveSubview: collection)
                notice = view
            }
        }
        // Nothing is said until it was read, or it would flash each time the panel opens.
        emptyLabel.isHidden = shown == nil || !sections.isEmpty || notice != nil
        collection.reloadData()
        setNeedsLayout()
        if clips.asksToClear { ask() }
    }

    private func turnOn() {
        model.keyFeedback(click: true)
        clips.turnOn()
    }

    private func item(at path: IndexPath) -> Clips.Item? {
        guard case .items(_, let items) = sections[path.section] else { return nil }
        return items[path.item]
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let frame = bounds
        if collection.frame != frame {
            collection.frame = frame
            layout.invalidateLayout()
        }
        emptyLabel.frame = frame.insetBy(dx: Design.Size.clipPadding, dy: 0)
        if let notice {
            let size = notice.sizeThatFits(frame.insetBy(dx: Design.Size.clipPadding, dy: 0).size)
            notice.frame = CGRect(x: Design.Size.clipPadding, y: max(0, frame.midY - size.height / 2), width: size.width, height: size.height)
        }
        bubble?.frame = bounds
    }

    // MARK: - Hold

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard let path = collection.indexPathForItem(at: gesture.location(in: collection)) else { return }
            model.keyFeedback()
            openMenu(at: path)
        case .changed:
            (bubble as? ClipMenu)?.track(gesture.location(in: self))
        case .ended:
            // Slid onto a choice and let go: picked. Let go without sliding: it stays open for a tap.
            (bubble as? ClipMenu)?.finishTracking()
        default:
            break
        }
    }

    private func openMenu(at path: IndexPath) {
        guard let item = item(at: path), let place = collection.layoutAttributesForItem(at: path)?.frame else { return }
        show(ClipMenu(for: item, cell: collection.convert(place, to: self)) { [weak self] choice in
            self?.closeBubble()
            if let choice {
                self?.model.keyFeedback(click: true)
                self?.perform(choice, on: item)
            }
        })
    }

    // MARK: - Bubbles

    /// The bin asks first. A keyboard can't show an alert.
    private func ask() {
        show(ClipQuestion { [weak self] isYes in
            guard let self else { return }
            model.keyFeedback(click: true)
            closeBubble()
            if isYes { clips.clear() } else { clips.cancelClearing() }
        })
    }

    private func show(_ new: ClipBubble) {
        closeBubble()
        bubble = new
        new.frame = bounds
        addSubview(new)
        new.layoutIfNeeded()
        UIAccessibility.post(notification: .layoutChanged, argument: new)
    }

    private func closeBubble() {
        bubble?.removeFromSuperview()
        bubble = nil
    }

    private func perform(_ choice: ClipMenu.Choice, on item: Clips.Item) {
        switch choice {
        case .favourite: clips.setFavourite(item.id, !item.isFavourite)
        case .edit: model.editClip(item.id)
        case .delete: clips.delete(item.id)
        }
    }

    #if PICTURES
    /// Holds the first recent one, for its picture.
    func stageMenu() {
        layoutIfNeeded()
        let recent = sections.firstIndex { if case .items(Strings.Clipboard.recent, _) = $0 { true } else { false } }
        openMenu(at: IndexPath(item: 0, section: recent ?? 0))
    }
    #endif
}

extension ClipPanelView: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        if case .items(_, let items) = sections[section] { items.count } else { 1 }
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        switch sections[path.section] {
        case .notice(let why):
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ClipNoticeCell.reuseID, for: path)
            (cell as? ClipNoticeCell)?.notice.show(why) { [weak self] in self?.turnOn() }
            return cell
        case .items(_, let items):
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ClipCell.reuseID, for: path)
            let item = items[path.item]
            (cell as? ClipCell)?.show(item)
            cell.accessibilityCustomActions = ClipMenu.Choice.allCases.map { choice in
                UIAccessibilityCustomAction(name: choice.title(for: item)) { [weak self] _ in
                    self?.perform(choice, on: item)
                    return true
                }
            }
            return cell
        }
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
                        at path: IndexPath) -> UICollectionReusableView {
        let view = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: ClipHeader.reuseID, for: path)
        if case .items(let title, _) = sections[path.section] { (view as? ClipHeader)?.label.text = title }
        return view
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> CGSize {
        if case .items = sections[section] { CGSize(width: bounds.width, height: Design.Size.emojiTitle) } else { .zero }
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        let isNotice = if case .notice = sections[section] { true } else { false }
        return UIEdgeInsets(top: isNotice ? Self.gap : 0, left: Self.gap, bottom: Self.gap, right: Self.gap)
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt path: IndexPath) -> CGSize {
        let width = max(1, collectionView.bounds.width - 2 * Self.gap)
        if case .notice(let why) = sections[path.section] {
            return CGSize(width: width, height: ClipNoticeCell.height(for: why, width: width))
        }
        return CGSize(width: ((width - Self.gap) / 2).rounded(.down), height: Design.Size.clipHeight)
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt path: IndexPath) -> Bool { item(at: path) != nil }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        collectionView.deselectItem(at: path, animated: false)
        guard let item = item(at: path) else { return }
        model.keyFeedback(click: true)
        model.typeClip(item.id)
    }
}

/// One copied text.
private final class ClipCell: UICollectionViewCell {
    static let reuseID = "clip"
    private let label = UILabel()
    private let star = UIImageView(image: UIImage(
        systemName: "star.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: Design.Size.clipStar, weight: .medium)))

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = KeyboardTheme.characterKey
        contentView.layer.cornerRadius = Design.Size.clipCorner
        contentView.layer.cornerCurve = .continuous
        label.font = .systemFont(ofSize: Design.Size.clipText)
        label.textColor = KeyboardTheme.text
        label.numberOfLines = Int(Design.Size.clipLines)
        contentView.addSubview(label)
        star.tintColor = KeyboardTheme.secondaryText
        contentView.addSubview(star)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        accessibilityHint = Strings.Clipboard.typeHint
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ item: Clips.Item) {
        label.text = item.start
        star.isHidden = !item.isFavourite
        accessibilityLabel = item.start
        accessibilityValue = item.isFavourite ? Strings.Clipboard.favourite : nil
        setNeedsLayout()
    }

    override var isHighlighted: Bool {
        didSet { contentView.backgroundColor = isHighlighted ? KeyboardTheme.characterKeyPressed : KeyboardTheme.characterKey }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let room = contentView.bounds.insetBy(dx: Design.Size.clipPadding, dy: Design.Size.clipPadding)
        let size = star.intrinsicContentSize
        star.frame = CGRect(x: room.maxX - size.width, y: room.minY, width: size.width, height: size.height)
        // At the top, or the texts of one row wouldn't line up.
        let width = star.isHidden ? room.width : star.frame.minX - Design.Size.clipGap - room.minX
        label.frame = CGRect(x: room.minX, y: room.minY, width: width,
                             height: min(room.height, label.sizeThatFits(CGSize(width: width, height: room.height)).height))
    }
}

private final class ClipHeader: UICollectionReusableView {
    static let reuseID = "header"
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: Design.Size.clipTitleText, weight: .semibold)
        label.textColor = KeyboardTheme.secondaryText
        label.accessibilityTraits = .header
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: Design.Size.clipGap + Design.Size.clipPadding, dy: 0)
    }
}

/// Why copies aren't kept, with a button that turns it on where that is all it takes.
private final class ClipNoticeView: UIView {
    private let stack = UIStackView()
    private let title = UILabel()
    private let hint = UILabel()
    private let button = UIButton(type: .custom)
    private var action: () -> Void = {}

    init() {
        super.init(frame: .zero)
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Design.Size.clipGap
        title.font = .systemFont(ofSize: Design.Size.clipEditorText, weight: .semibold)
        title.textColor = KeyboardTheme.text
        hint.font = .systemFont(ofSize: Design.Size.clipText)
        hint.textColor = KeyboardTheme.secondaryText
        for label in [title, hint] {
            label.numberOfLines = 0
            label.textAlignment = .center
            stack.addArrangedSubview(label)
        }
        button.setTitle(Strings.Clipboard.turnOn, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: Design.Size.stripButtonText, weight: .semibold)
        button.setTitleColor(KeyboardTheme.onAccent, for: .normal)
        button.backgroundColor = KeyboardTheme.accent
        button.layer.cornerRadius = Design.Size.stripMic / 2
        button.addAction(UIAction { [weak self] _ in self?.action() }, for: .touchUpInside)
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 2 * Design.Size.touchTarget + Design.Size.clipPadding).isActive = true
        button.heightAnchor.constraint(equalToConstant: Design.Size.stripMic).isActive = true
        stack.addArrangedSubview(button)
        stack.setCustomSpacing(Design.Size.clipPadding, after: hint)
        addSubview(stack)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ why: Clips.Notice, turnOn: @escaping () -> Void) {
        action = turnOn
        title.text = why == .off ? Strings.Clipboard.off : nil
        hint.text = switch why {
        case .off: Strings.Clipboard.offHint
        case .noFullAccess: Strings.Message.fullAccessOff
        case .notAllowed: Strings.Clipboard.notAllowed
        }
        title.isHidden = why != .off
        button.isHidden = why != .off
        setNeedsLayout()
    }

    /// As wide as it may be, and as high as its text.
    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let fitting = stack.systemLayoutSizeFitting(CGSize(width: size.width, height: 0), withHorizontalFittingPriority: .required,
                                                    verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: size.width, height: fitting.height.rounded(.up))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        stack.frame = bounds
    }
}

/// The same above the texts, as a card.
private final class ClipNoticeCell: UICollectionViewCell {
    static let reuseID = "notice"
    let notice = ClipNoticeView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = KeyboardTheme.characterKey
        contentView.layer.cornerRadius = Design.Size.clipCorner
        contentView.layer.cornerCurve = .continuous
        contentView.addSubview(notice)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func height(for why: Clips.Notice, width: CGFloat) -> CGFloat {
        let view = ClipNoticeView()
        view.show(why) {}
        return view.sizeThatFits(CGSize(width: width - 2 * Design.Size.clipPadding, height: 0)).height + 2 * Design.Size.clipPadding
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        notice.frame = contentView.bounds.insetBy(dx: Design.Size.clipPadding, dy: Design.Size.clipPadding)
    }
}

/// A bubble over the panel: below, above or at the side of what it is about, or in the middle. Covers the panel, so a tap
/// anywhere else closes it.
private class ClipBubble: UIView {
    let bubble = UIView()
    private let cell: CGRect?

    init(beside cell: CGRect?) {
        self.cell = cell
        super.init(frame: .zero)
        accessibilityViewIsModal = true
        bubble.backgroundColor = KeyboardTheme.popup
        bubble.layer.cornerRadius = Design.Size.clipCorner
        bubble.layer.cornerCurve = .continuous
        bubble.layer.shadowColor = UIColor.black.cgColor
        bubble.layer.shadowOpacity = 0.3
        bubble.layer.shadowRadius = 8
        bubble.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(bubble)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var bubbleSize: CGSize { .zero }
    func close() {}
    /// In the bubble.
    func pick(at point: CGPoint) {}

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: bubble)
        if bubble.bounds.contains(point) { pick(at: point) } else { close() }
    }

    override func accessibilityPerformEscape() -> Bool {
        close()
        return true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let gap = Design.Size.chipGap, size = bubbleSize
        var origin = CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        if let cell {
            let below = cell.maxY + gap, above = cell.minY - gap - size.height
            origin.x = cell.midX - size.width / 2
            if below + size.height <= bounds.height - gap {
                origin.y = below
            } else if above >= gap {
                origin.y = above
            } else {
                origin = CGPoint(x: cell.midX < bounds.midX ? cell.maxX + gap : cell.minX - gap - size.width, y: cell.midY - size.height / 2)
            }
        }
        origin.x = max(gap, min(origin.x, bounds.width - size.width - gap))
        origin.y = max(gap, min(origin.y, bounds.height - size.height - gap))
        bubble.frame = CGRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: size)
    }
}

/// "Delete all but the favourites?"
private final class ClipQuestion: ClipBubble {
    private static let padding = Design.Size.clipPadding + Design.Size.clipGap
    private static let buttonWidth = 2.5 * Design.Size.touchTarget
    private let answer: (Bool) -> Void
    private let label = UILabel()
    private let buttons: [UIButton]

    init(answer: @escaping (Bool) -> Void) {
        self.answer = answer
        buttons = [(Strings.Clipboard.cancel, false), (Strings.Clipboard.clear, true)].map { title, isYes in
            let button = UIButton(type: .custom)
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: Design.Size.stripButtonText, weight: .semibold)
            button.setTitleColor(isYes ? KeyboardTheme.onAccent : KeyboardTheme.accent, for: .normal)
            button.backgroundColor = isYes ? KeyboardTheme.accent : KeyboardTheme.accent.withAlphaComponent(Design.Opacity.sideButton)
            button.layer.cornerRadius = Design.Size.stripMic / 2
            button.addAction(UIAction { _ in answer(isYes) }, for: .touchUpInside)
            return button
        }
        super.init(beside: nil)
        label.text = Strings.Clipboard.clearQuestion
        label.font = .systemFont(ofSize: Design.Size.suggestionText, weight: .medium)
        label.textColor = KeyboardTheme.text
        label.textAlignment = .center
        label.numberOfLines = 0
        bubble.addSubview(label)
        buttons.forEach(bubble.addSubview)
    }

    override func close() { answer(false) }

    private var width: CGFloat { 2 * Self.buttonWidth + Design.Size.stripButtonGap }
    private var textHeight: CGFloat { label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height.rounded(.up) }

    override var bubbleSize: CGSize {
        CGSize(width: width + 2 * Self.padding, height: textHeight + Design.Size.stripMic + 3 * Self.padding)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = CGRect(x: Self.padding, y: Self.padding, width: width, height: textHeight)
        for (i, button) in buttons.enumerated() {
            button.frame = CGRect(x: Self.padding + CGFloat(i) * (Self.buttonWidth + Design.Size.stripButtonGap),
                                  y: label.frame.maxY + Self.padding, width: Self.buttonWidth, height: Design.Size.stripMic)
        }
    }
}

/// What can be done with one.
private final class ClipMenu: ClipBubble {
    enum Choice: CaseIterable {
        case favourite, edit, delete

        func title(for item: Clips.Item) -> String {
            switch self {
            case .favourite: item.isFavourite ? Strings.Clipboard.unfavourite : Strings.Clipboard.favourite
            case .edit: Strings.Clipboard.edit
            case .delete: Strings.Clipboard.delete
            }
        }

        func symbol(for item: Clips.Item) -> String {
            switch self {
            case .favourite: item.isFavourite ? "star.fill" : "star"
            case .edit: "pencil"
            case .delete: "trash"
            }
        }
    }

    /// Nil when it was closed without one.
    private let onPick: (Choice?) -> Void
    private let options: [ClipMenuOption]
    private var highlighted: Int?

    init(for item: Clips.Item, cell: CGRect, onPick: @escaping (Choice?) -> Void) {
        self.onPick = onPick
        options = Choice.allCases.map { ClipMenuOption(title: $0.title(for: item), symbol: $0.symbol(for: item)) }
        super.init(beside: cell)
        for (option, choice) in zip(options, Choice.allCases) {
            option.onActivate = { onPick(choice) }
            bubble.addSubview(option)
        }
    }

    override func close() { onPick(nil) }
    override func pick(at point: CGPoint) { if let i = option(at: point) { onPick(Choice.allCases[i]) } }

    override var bubbleSize: CGSize {
        CGSize(width: options.map(\.fittingWidth).max() ?? 0, height: CGFloat(options.count) * Design.Size.touchTarget)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (i, option) in options.enumerated() {
            option.frame = CGRect(x: 0, y: CGFloat(i) * Design.Size.touchTarget, width: bubble.bounds.width, height: Design.Size.touchTarget)
        }
    }

    private func option(at point: CGPoint) -> Int? { options.firstIndex { $0.frame.contains(point) } }

    /// The finger that held the item, sliding.
    func track(_ point: CGPoint) {
        highlighted = option(at: convert(point, to: bubble))
        for (i, option) in options.enumerated() {
            option.backgroundColor = i == highlighted ? KeyboardTheme.secondaryText.withAlphaComponent(Design.Opacity.divider) : .clear
        }
    }

    func finishTracking() { if let highlighted { onPick(Choice.allCases[highlighted]) } }
}

private final class ClipMenuOption: UIView {
    private static let iconWidth = Design.Size.emojiBarSymbol + 2 * Design.Size.clipGap
    private let icon = UIImageView()
    private let label = UILabel()
    var onActivate: (() -> Void)?

    init(title: String, symbol: String) {
        super.init(frame: .zero)
        layer.cornerRadius = Design.Size.clipCorner
        layer.cornerCurve = .continuous
        icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: Design.Size.emojiBarSymbol, weight: .medium))
        icon.tintColor = KeyboardTheme.text
        icon.contentMode = .center
        addSubview(icon)
        label.text = title
        label.font = .systemFont(ofSize: Design.Size.stripButtonText, weight: .medium)
        label.textColor = KeyboardTheme.text
        addSubview(label)
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func accessibilityActivate() -> Bool {
        onActivate?()
        return true
    }

    private static let edge = Design.Size.clipPadding
    var fittingWidth: CGFloat {
        (Self.edge + Self.iconWidth + Design.Size.clipGap + label.intrinsicContentSize.width + 2 * Self.edge).rounded(.up)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        icon.frame = CGRect(x: Self.edge, y: 0, width: Self.iconWidth, height: bounds.height)
        let x = icon.frame.maxX + Design.Size.clipGap
        label.frame = CGRect(x: x, y: 0, width: bounds.width - x, height: bounds.height)
    }
}
