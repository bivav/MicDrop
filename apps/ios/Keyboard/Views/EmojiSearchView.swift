import Accessibility
import DictationCore
import UIKit

/// Emoji search: the query in place of the strip, and one row of results in place of the number row.
///
/// ```
///  🔍 heart|                    ✕
///  ❤️ 🩷 🧡 💛 …  scrolling sideways
/// ```
/// The letter keys below type the query (see `KeyboardModel.EmojiMode`). Like the panel, this exists only while
/// open, and the search index with it.
final class EmojiSearchView: UIView {
    private static let sideInset = Design.Size.emojiInset

    private let model: KeyboardModel
    private let renderer: EmojiRenderer
    /// Nil for the moment it takes to build, off the main thread so that opening never stutters.
    private var search: EmojiSearch?
    /// As drawn: in the remembered skin tone. Changes only with the query, so a pick doesn't move the row.
    private var results: [String] = []

    private let field = UIView()
    private let icon = UIImageView()
    private let queryLabel = UILabel()
    private let caret = UIView()
    private let closeButton = UIButton(type: .custom)
    private let layout = UICollectionViewFlowLayout()
    private let collection: UICollectionView
    private let emptyLabel = UILabel()

    init(model: KeyboardModel) {
        self.model = model
        renderer = EmojiRenderer(pointSize: Design.Size.emojiText, scale: UITraitCollection.current.displayScale > 0
            ? UITraitCollection.current.displayScale : 3)
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = UIEdgeInsets(top: 0, left: Self.sideInset, bottom: 0, right: Self.sideInset)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        backgroundColor = KeyboardTheme.background

        field.backgroundColor = KeyboardTheme.characterKey
        field.layer.cornerCurve = .continuous
        field.isAccessibilityElement = true
        field.accessibilityLabel = Strings.Emoji.search
        field.accessibilityTraits = .searchField
        addSubview(field)
        icon.image = UIImage(systemName: "magnifyingglass",
                             withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium))
        icon.tintColor = KeyboardTheme.secondaryText
        icon.contentMode = .center
        field.addSubview(icon)
        queryLabel.font = .systemFont(ofSize: 17)
        queryLabel.lineBreakMode = .byTruncatingHead // the end is where the typing happens
        field.addSubview(queryLabel)
        caret.backgroundColor = KeyboardTheme.accent
        caret.layer.cornerRadius = 1
        field.addSubview(caret)

        closeButton.setImage(UIImage(systemName: "xmark",
                                     withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)),
                             for: .normal)
        closeButton.tintColor = KeyboardTheme.secondaryText
        closeButton.accessibilityLabel = Strings.Emoji.closeSearch
        closeButton.addAction(UIAction { [weak self] _ in
            self?.model.keyFeedback(click: true)
            self?.model.closeEmojiSearch()
        }, for: .touchUpInside)
        addSubview(closeButton)

        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.delaysContentTouches = false
        collection.register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.reuseID)
        collection.dataSource = self
        collection.delegate = self
        addSubview(collection)

        emptyLabel.text = Strings.Emoji.none
        emptyLabel.font = .systemFont(ofSize: 15)
        emptyLabel.textColor = KeyboardTheme.secondaryText
        emptyLabel.textAlignment = .center
        emptyLabel.isHidden = true
        addSubview(emptyLabel)

        queryChanged()
        Task { [weak self] in
            let search = await Task.detached(priority: .userInitiated) { EmojiSearch() }.value
            guard let self else { return }
            self.search = search
            self.updateResults()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Where VoiceOver lands when search opens.
    var initialFocus: UIView { field }

    // MARK: - Query

    func queryChanged() {
        let query = model.emojiQuery
        queryLabel.text = query.isEmpty ? Strings.Emoji.search : query
        queryLabel.textColor = query.isEmpty ? KeyboardTheme.secondaryText : KeyboardTheme.text
        field.accessibilityValue = query
        setNeedsLayout()
        blinkCaret()
        updateResults()
    }

    private func updateResults() {
        let query = model.emojiQuery
        let history = model.emojiHistory
        let found: [String]
        if query.isEmpty {
            // Recents are kept with their tone, so they show exactly as they were typed.
            found = history.recents.isEmpty
                ? EmojiSearch.suggestions(recents: []).map(history.preferred)
                : EmojiSearch.suggestions(recents: history.recents)
        } else {
            guard let search else { return } // still building: it calls this again
            found = search.results(for: query, recents: history.recents).map(history.preferred)
        }
        emptyLabel.isHidden = !found.isEmpty
        guard found != results else { return }
        results = found
        collection.reloadData()
        collection.contentOffset = .zero
    }

    /// Solid while typing, then blinking, like the system's. Added again whenever the view comes on screen,
    /// because layers drop their animations off it.
    private func blinkCaret() {
        caret.layer.removeAnimation(forKey: "blink")
        guard !AccessibilitySettings.prefersNonBlinkingTextInsertionIndicator else { return }
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0, 0, 1]
        blink.keyTimes = [0, 0.5, 0.6, 0.9, 1]
        blink.duration = 1.1
        blink.repeatCount = .infinity
        caret.layer.add(blink, forKey: "blink")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { blinkCaret() }
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, strip = KeyboardTheme.stripHeight
        guard w > 0, bounds.height > strip else { return }
        closeButton.frame = CGRect(x: w - 48, y: 0, width: 48, height: strip)
        field.frame = CGRect(x: 8, y: 5, width: w - 48 - 8, height: strip - 9)
        field.layer.cornerRadius = field.bounds.height / 2
        icon.frame = CGRect(x: 8, y: 0, width: 24, height: field.bounds.height)
        layoutQuery()

        let row = CGRect(x: 0, y: strip, width: w, height: bounds.height - strip)
        // The panel's columns, so the emoji are the same size in both.
        let item = CGSize(width: ((w - Self.sideInset) / Design.Size.emojiColumns).rounded(.down), height: row.height)
        if layout.itemSize != item || collection.frame != row {
            layout.itemSize = item
            collection.frame = row
        }
        emptyLabel.frame = row
    }

    private func layoutQuery() {
        let x = icon.frame.maxX + 4
        let room = field.bounds.width - x - 16
        let query = model.emojiQuery
        // Measured as a string: it counts the space just typed, which moves the caret.
        let typed = (query as NSString).size(withAttributes: [.font: queryLabel.font as Any]).width.rounded(.up)
        let width = query.isEmpty ? room : min(room, typed)
        queryLabel.frame = CGRect(x: x + (query.isEmpty ? 3 : 0), y: 0, width: width, height: field.bounds.height)
        caret.frame = CGRect(x: x + (query.isEmpty ? 0 : width + 1), y: field.bounds.midY - 10, width: 2, height: 20)
    }
}

extension EmojiSearchView: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { results.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: EmojiCell.reuseID, for: path)
        let emoji = results[path.item]
        (cell as? EmojiCell)?.show(emoji, image: renderer.image(emoji))
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        collectionView.deselectItem(at: path, animated: false)
        model.keyFeedback(click: true)
        model.insertEmoji(results[path.item])
    }
}
