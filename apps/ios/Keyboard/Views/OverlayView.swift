import SwiftUI
import UIKit

/// Something of glass over the bar and the keys: what the three dots become. A touch beside it only closes it: no key is
/// typed and no other button pressed.
final class OverlayView: UIView {
    private let host: UIHostingController<AnyView>
    private let isOpen: () -> Bool
    private let isInside: (CGPoint) -> Bool
    private let close: () -> Void

    init(_ content: some View, isOpen: @escaping () -> Bool, isInside: @escaping (CGPoint) -> Bool, close: @escaping () -> Void) {
        host = UIHostingController(rootView: AnyView(content))
        self.isOpen = isOpen
        self.isInside = isInside
        self.close = close
        super.init(frame: .zero)
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(host.view)
        accessibilityViewIsModal = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Over all of `view`.
    func cover(_ view: UIView) {
        frame = view.bounds
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(self)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isOpen() else { return nil } // while it closes, what is below works again
        return isInside(point) ? super.hitTest(point, with: event) : self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { close() }

    override func accessibilityPerformEscape() -> Bool {
        close()
        return true
    }
}
