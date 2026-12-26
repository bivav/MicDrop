import DictationCore
import SwiftUI
import UIKit

/// The clipboard panel: in the place of the keys, all of them (the bar stays, and lies over it).
///
/// ```
///  [ 12 Example       ★ ] [ Thanks, I'll get ★ ]   two columns of cards as high as their texts, scrolling under the bar
///  [ Street, Kathmandu  ] [ back to you today.  ]
///  [ 🔗 example.com     ] [ Order 48213         ]
/// ```
/// Favourites come first. Tap to type; hold for iOS's own menu (`ClipTile`). The bar has the way back and the bin. Exists only
/// while open, and draws only what is on the screen.
final class ClipPanelView: UIView {
    private enum Entry: Hashable { case notice, card(UUID) }

    /// Cards go on so far under the bar, and vanish there.
    private static let under: CGFloat = 12 // not in shared/design: a test on the iPhone first

    private let model: KeyboardModel
    private var clips: Clips { model.clips }
    private var items: [UUID: Clips.Item] = [:]
    /// All that scrolls, behind the soft edge.
    private let stage = UIView()
    private let edge = CAGradientLayer()
    private let layout = ClipLayout()
    private let collection: UICollectionView
    private var source: UICollectionViewDiffableDataSource<Int, Entry>?
    /// In the middle while there is nothing else to show.
    private var empty: UIHostingController<ClipEmpty>?
    /// This one is being edited: its card has become the field.
    private var edited: UUID?
    /// The field is on its way back to this one.
    private var landing: (id: UUID, field: UIView)?
    private var hasShownCards = false
    /// The menu is on its way back into its card: what was picked shows when that is there again.
    private var closing: Task<Void, Never>?

    init(model: KeyboardModel) {
        self.model = model
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        backgroundColor = KeyboardTheme.background

        edge.colors = [UIColor.clear, .black, .black, UIColor.black.withAlphaComponent(0.2)].map { ($0 as UIColor).cgColor }
        stage.layer.mask = edge
        addSubview(stage)
        collection.backgroundColor = .clear
        collection.keepsEdgesClear()
        collection.contentInset.top = Self.under
        collection.verticalScrollIndicatorInsets.top = Self.under
        collection.showsVerticalScrollIndicator = false
        collection.alwaysBounceVertical = true
        collection.delaysContentTouches = false
        collection.allowsSelection = false // the cards are buttons
        stage.addSubview(collection)
        layout.isNotice = { [weak self] path in self?.source?.itemIdentifier(for: path) == .notice }
        layout.id = { [weak self] in
            if case .card(let id) = self?.source?.itemIdentifier(for: $0) { id } else { nil }
        }
        layout.height = { [weak self] path, width in self?.height(at: path, width: width) ?? 0 }
        connect()

        clips.onChange = { [weak self] in if self?.closing == nil { self?.reload() } }
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Content

    private func connect() {
        let card = UICollectionView.CellRegistration<UICollectionViewCell, Clips.Item> { [weak self] cell, _, item in
            cell.contentConfiguration = UIHostingConfiguration { ClipTile(item: item) { self?.pick($0, item) } }.margins(.all, 0)
            cell.backgroundConfiguration = .clear()
        }
        let notice = UICollectionView.CellRegistration<UICollectionViewCell, String> { cell, _, text in
            cell.contentConfiguration = UIHostingConfiguration {
                Text(text).font(.system(size: Design.Size.clipText)).foregroundStyle(Color.keyboardSecondary)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            .margins(.all, 0)
        }
        source = UICollectionViewDiffableDataSource(collectionView: collection) { [weak self] collection, path, entry in
            switch entry {
            case .notice:
                return collection.dequeueConfiguredReusableCell(using: notice, for: path, item: self?.noticeText)
            case .card(let id):
                let cell = collection.dequeueConfiguredReusableCell(using: card, for: path, item: self?.items[id])
                cell.contentView.alpha = self?.edited == id || self?.landing?.id == id ? 0 : 1
                return cell
            }
        }
    }

    private var noticeText: String? {
        switch clips.notice {
        case .off: Strings.Clipboard.offHint
        case .noFullAccess: Strings.Message.fullAccessOff
        case .notAllowed: Strings.Clipboard.notAllowed
        case nil: nil
        }
    }

    private func reload() {
        let shown = clips.shown, all = (shown?.favourites ?? []) + (shown?.recent ?? []), old = items
        items = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
        showEmpty(all.isEmpty && (clips.notice.map { $0 != .notAllowed || shown != nil } ?? (shown != nil)))
        guard let source else { return }
        var new = NSDiffableDataSourceSnapshot<Int, Entry>()
        new.appendSections([0])
        if clips.notice != nil, !all.isEmpty { new.appendItems([.notice]) }
        new.appendItems(all.map { .card($0.id) })
        let known = Set(source.snapshot().itemIdentifiers)
        new.reconfigureItems(new.itemIdentifiers.filter {
            guard known.contains($0), case .card(let id) = $0 else { return false }
            return old[id] != items[id]
        })
        guard hasShownCards, window != nil, !UIAccessibility.isReduceMotionEnabled else {
            source.apply(new, animatingDifferences: false)
            arrive()
            return land()
        }
        for path in collection.indexPathsForVisibleItems {
            guard case .card(let id) = source.itemIdentifier(for: path), items[id] == nil, let item = old[id],
                  let cell = collection.cellForItem(at: path) else { continue }
            sayGoodbye(to: item, at: cell.frame)
            cell.contentView.alpha = 0
        }
        UIView.animate(springDuration: 0.45, bounce: 0.14, options: [.allowUserInteraction, .beginFromCurrentState]) { source.apply(new, animatingDifferences: true) }
    }

    /// It shrinks away where it was, or flies into the bin. Its cell is empty at once: iOS would leave it there, fading.
    private func sayGoodbye(to item: Clips.Item, at place: CGRect) {
        let card = UIHostingConfiguration { ClipCard(item: item) }.margins(.all, 0).makeContentView()
        UIView.performWithoutAnimation {
            card.frame = place
            collection.insertSubview(card, at: 0)
            card.layoutIfNeeded()
        }
        let bin = clips.isClearing ? BarMenu.home(in: bounds.width) : nil
        UIView.animate(springDuration: bin == nil ? 0.32 : 0.45, bounce: 0) { [collection] in // not in shared/design: a test on the iPhone first
            if let bin { card.center = CGPoint(x: bin.midX, y: collection.bounds.minY - 4) }
            card.transform = CGAffineTransform(scaleX: 0.15, y: 0.15)
            card.alpha = 0
        } completion: { _ in card.removeFromSuperview() }
    }

    /// The first cards come after the panel, one a little behind the other.
    private func arrive() {
        guard !hasShownCards, !items.isEmpty else { return }
        hasShownCards = true
        guard !UIAccessibility.isReduceMotionEnabled, window != nil else { return }
        collection.layoutIfNeeded()
        for path in collection.indexPathsForVisibleItems {
            guard let cell = collection.cellForItem(at: path) else { continue }
            let row = cell.frame.minY / 50 // those beside each other come together
            cell.transform = CGAffineTransform(translationX: 40 + 30 * row, y: 0)
            UIView.animate(springDuration: 0.55, bounce: 0.18, delay: 0.035 * row, options: .allowUserInteraction) { cell.transform = .identity }
        }
    }

    private func showEmpty(_ shows: Bool) {
        guard shows != (empty != nil) else { return }
        guard shows else {
            let old = empty?.view
            empty = nil
            UIView.animate(springDuration: 0.3) {
                old?.alpha = 0
                old?.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
            } completion: { _ in old?.removeFromSuperview() }
            return
        }
        let new = UIHostingController(rootView: ClipEmpty(clips: clips) { [weak self] in
            self?.model.keyFeedback(click: true)
            self?.clips.turnOn()
        })
        new.view.backgroundColor = .clear
        new.safeAreaRegions = []
        new.view.frame = bounds
        addSubview(new.view)
        empty = new
        guard hasShownCards else { return }
        (new.view.alpha, new.view.transform) = (0, CGAffineTransform(scaleX: 0.9, y: 0.9))
        UIView.animate(springDuration: 0.45, bounce: 0.2, delay: 0.2) { (new.view.alpha, new.view.transform) = (1, .identity) }
    }

    private func item(at path: IndexPath) -> Clips.Item? {
        guard case .card(let id) = source?.itemIdentifier(for: path) else { return nil }
        return items[id]
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let frame = CGRect(x: 0, y: -Self.under, width: bounds.width, height: bounds.height + Self.under)
        if stage.bounds.size != frame.size {
            stage.bounds.size = frame.size
            stage.center = CGPoint(x: frame.midX, y: frame.midY)
            collection.frame = stage.bounds
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            edge.frame = stage.bounds
            edge.locations = [0, NSNumber(value: Self.under / max(1, frame.height)), NSNumber(value: 1 - 14 / max(1, frame.height)), 1]
            CATransaction.commit()
            layout.invalidateLayout()
        }
        empty?.view.frame = bounds
    }

    private func height(at path: IndexPath, width: CGFloat) -> CGFloat {
        if let item = item(at: path) { return ClipCard.height(of: item, width: width) }
        return ((noticeText ?? "") as NSString).boundingRect(with: CGSize(width: width - 2 * ClipCard.corner, height: .greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin, attributes: [.font: UIFont.systemFont(ofSize: Design.Size.clipText)], context: nil).height + 12
    }

    // MARK: - What a card can do

    private func pick(_ choice: ClipTile.Choice, _ item: Clips.Item) {
        model.keyFeedback(click: true)
        switch choice {
        case .type: model.typeClip(item.id)
        case .favourite:
            clips.setFavourite(item.id, !item.isFavourite)
            waitForTheMenu(item.id)
        case .edit: model.editClip(item.id)
        case .delete:
            clips.delete(item.id)
            waitForTheMenu(item.id)
        }
    }

    private func waitForTheMenu(_ id: UUID) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        closing?.cancel()
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.36)) // not in shared/design: as long as iOS takes
            guard !Task.isCancelled, let self else { return }
            closing = nil
            layout.front = id
            reload()
        }
    }

    /// The card of a text that will be edited, as the field takes over from it: where it is in the keyboard.
    func give(_ id: UUID) -> CGRect? {
        guard let whole = superview, let path = source?.indexPath(for: .card(id)), let place = collection.layoutAttributesForItem(at: path)?.frame else { return nil }
        edited = id
        collection.cellForItem(at: path)?.contentView.alpha = 0
        return collection.convert(place, to: whole)
    }

    /// The field where a text was edited, at `place` in the keyboard, becomes its card again, as soon as the cards are read.
    func take(_ field: UIView, for id: UUID, at place: CGRect) {
        guard !UIAccessibility.isReduceMotionEnabled, let whole = superview else { return }
        landing = (id, field)
        whole.insertSubview(field, aboveSubview: self) // under the bar
        field.frame = place
        land()
    }

    private func land() {
        guard let (id, field) = landing, field.layer.animationKeys()?.isEmpty != false, clips.shown != nil else { return }
        layoutIfNeeded()
        guard let item = items[id], let path = source?.indexPath(for: .card(id)), let whole = superview,
              let there = collection.layoutAttributesForItem(at: path)?.frame else {
            field.removeFromSuperview()
            return landing = nil
        }
        if !collection.bounds.insetBy(dx: 0, dy: Self.under).contains(there) {
            collection.scrollToItem(at: path, at: .centeredVertically, animated: false)
            collection.layoutIfNeeded()
        }
        let home = collection.convert(there, to: whole), text = field.subviews.first
        let card = UIHostingConfiguration { ClipCard(item: item) }.margins(.all, 0).makeContentView()
        collection.cellForItem(at: path)?.contentView.alpha = 0
        UIView.performWithoutAnimation {
            card.frame = CGRect(origin: .zero, size: home.size)
            card.alpha = 0
            field.addSubview(card)
            card.layoutIfNeeded()
        }
        UIView.animate(springDuration: 0.46, bounce: 0.16, options: .allowUserInteraction) { // not in shared/design: a test on the iPhone first
            field.frame = home
            text?.frame.origin.y = (home.height - (text?.frame.height ?? 0)) / 2
            text?.alpha = 0
            field.backgroundColor = .clear // the card has its own
            card.alpha = 1
        } completion: { [weak self] _ in
            field.removeFromSuperview()
            guard let self else { return }
            landing = nil
            if let path = source?.indexPath(for: .card(id)) { collection.cellForItem(at: path)?.contentView.alpha = 1 }
        }
    }

    /// With the panel goes what lies over it.
    override func willMove(toSuperview new: UIView?) {
        super.willMove(toSuperview: new)
        if new == nil { landing?.field.removeFromSuperview() }
    }
}

/// Two columns of cards as high as their texts: the next one goes where there is more room, and stays in its column as long as
/// the panel is open, so that few of them move when one comes or goes. A notice is as wide as both.
private final class ClipLayout: UICollectionViewLayout {
    var height: (IndexPath, CGFloat) -> CGFloat = { _, _ in 0 }
    var id: (IndexPath) -> UUID? = { _ in nil }
    /// It moves over the others.
    var front: UUID?
    /// Those on the left.
    private var sides: [UUID: Bool] = [:]
    private static let uneven: CGFloat = 110 // not in shared/design: a test on the iPhone first
    private var places: [UICollectionViewLayoutAttributes] = []
    private var end: CGFloat = 0
    private var going: Set<IndexPath> = []

    override func prepare() {
        super.prepare()
        places = []
        guard let collectionView, collectionView.numberOfSections > 0 else { return end = 0 }
        let side = KeyboardTheme.sideMargin, gap = ClipCard.gap, whole = collectionView.bounds.width - 2 * side
        let column = ((whole - gap) / 2).rounded(.down)
        guard column > 0 else { return end = 0 }
        var ends: [CGFloat] = [3, 3]
        for i in 0..<collectionView.numberOfItems(inSection: 0) {
            let path = IndexPath(item: i, section: 0), place = UICollectionViewLayoutAttributes(forCellWith: path)
            if isNotice(path) {
                let height = height(path, whole)
                place.frame = CGRect(x: side, y: ends[0], width: whole, height: height)
                ends = [ends[0] + height + gap, ends[0] + height + gap]
            } else {
                let id = id(path), height = height(path, column), isLeftShorter = ends[0] <= ends[1]
                let isLeft = abs(ends[0] - ends[1]) > Self.uneven ? isLeftShorter : id.flatMap { sides[$0] } ?? isLeftShorter
                if let id { sides[id] = isLeft }
                place.zIndex = id != nil && id == front ? 1 : 0
                place.frame = CGRect(x: isLeft ? side : side + whole - column, y: ends[isLeft ? 0 : 1], width: column, height: height)
                ends[isLeft ? 0 : 1] += height + gap
            }
            places.append(place)
        }
        end = ends.max() ?? 0
    }

    var isNotice: (IndexPath) -> Bool = { _ in false }

    override var collectionViewContentSize: CGSize { CGSize(width: collectionView?.bounds.width ?? 0, height: end) }
    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? { places.filter { $0.frame.intersects(rect) } }
    override func layoutAttributesForItem(at path: IndexPath) -> UICollectionViewLayoutAttributes? { path.item < places.count ? places[path.item] : nil }
    override func shouldInvalidateLayout(forBoundsChange new: CGRect) -> Bool { new.width != collectionView?.bounds.width }

    override func prepare(forCollectionViewUpdates updates: [UICollectionViewUpdateItem]) {
        super.prepare(forCollectionViewUpdates: updates)
        going = Set(updates.filter { $0.updateAction == .delete }.compactMap(\.indexPathBeforeUpdate))
    }

    override func finalizeCollectionViewUpdates() {
        super.finalizeCollectionViewUpdates()
        going = []
    }

    override func initialLayoutAttributesForAppearingItem(at path: IndexPath) -> UICollectionViewLayoutAttributes? {
        let place = super.initialLayoutAttributesForAppearingItem(at: path)
        if place?.alpha == 0 { place?.transform = CGAffineTransform(scaleX: 0.7, y: 0.7) }
        return place
    }

    override func finalLayoutAttributesForDisappearingItem(at path: IndexPath) -> UICollectionViewLayoutAttributes? {
        let place = super.finalLayoutAttributesForDisappearingItem(at: path)
        if going.contains(path) { place?.isHidden = true } // `sayGoodbye`
        return place
    }
}
