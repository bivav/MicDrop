import CoreGraphics
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Draws the icons of `shared/design/icons.json`: a line of `iconStroke` at any size. Nothing is filled but
/// what is chosen: the page in the tab bar, a favourite's star, shift while it is on.
extension LineIcon {
    struct Part: Sendable {
        /// How it looks while the icon is chosen.
        enum Chosen: Sendable {
            case fill, line
            /// Left out of what is filled: its line, or its inside. A ring's line is drawn again.
            case cut, hole, ring
        }

        let data: String
        /// Lucide fills it too: a hole in a key.
        let isDot: Bool
        let chosen: Chosen?

        init(_ data: String, isDot: Bool = false, chosen: Chosen? = nil) {
            (self.data, self.isDot, self.chosen) = (data, isDot, chosen)
        }

        func path(_ scale: CGFloat) -> CGPath {
            let path = CGMutablePath()
            var words = data.split(separator: " ")[...]
            func point() -> CGPoint {
                let two = words.prefix(2).compactMap { Double($0) }
                words = words.dropFirst(2)
                return CGPoint(x: two[0] * scale, y: two[1] * scale)
            }
            while let command = words.popFirst() {
                switch command {
                case "M": path.move(to: point())
                case "L": path.addLine(to: point())
                case "C":
                    let first = point(), second = point()
                    path.addCurve(to: point(), control1: first, control2: second)
                default: path.closeSubpath()
                }
            }
            return path
        }
    }

    private static let box: CGFloat = 24
    private var parts: [Part] { Self.parts[self] ?? [] }

    /// Only some have a drawing for it.
    public var canBeChosen: Bool { parts.contains { $0.chosen != nil } }

    /// All its lines, `size` across.
    public func path(in size: CGFloat) -> CGPath {
        let all = CGMutablePath()
        for part in parts { all.addPath(part.path(size / Self.box)) }
        return all
    }

    /// In black, from the top left.
    public func draw(in context: CGContext, size: CGFloat, isChosen: Bool = false) {
        assert(!isChosen || canBeChosen, "\(rawValue) has no “chosen” in shared/design/icons.json")
        let parts = parts.map { ($0, $0.path(size / Self.box)) }, isChosen = isChosen && canBeChosen
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineWidth(Design.Size.iconStroke)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.beginTransparencyLayer(auxiliaryInfo: nil) // what is left out is left out of the icon, not of what is below it
        defer { context.endTransparencyLayer() }

        func draw(_ path: CGPath, _ mode: CGPathDrawingMode, clears: Bool = false) {
            context.setBlendMode(clears ? .clear : .normal)
            context.addPath(path)
            context.drawPath(using: mode)
        }
        guard isChosen else {
            for (part, path) in parts { draw(path, part.isDot ? .fillStroke : .stroke) }
            return
        }
        for (part, path) in parts where part.chosen == .fill { draw(path, .fillStroke) }
        for (part, path) in parts where part.chosen == .line { draw(path, .stroke) }
        for (part, path) in parts {
            switch part.chosen {
            case .cut: draw(path, .stroke, clears: true)
            case .hole: draw(path, .fill, clears: true)
            case .ring: draw(path, .fill, clears: true); draw(path, .stroke)
            case .fill, .line, nil: break
            }
        }
    }

    func picture(size: CGFloat, scale: CGFloat, isChosen: Bool = false) -> CGImage? {
        let side = Int((size * scale).rounded(.up))
        guard side > 0, let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: scale, y: -scale)
        draw(in: context, size: size, isChosen: isChosen)
        return context.makeImage()
    }

    // MARK: - On screen

    private struct Look: Hashable { let icon: LineIcon, size: CGFloat, scale: CGFloat, isChosen: Bool }
    @MainActor private static var pictures: [Look: CGImage] = [:]

    @MainActor fileprivate func shown(size: CGFloat, isChosen: Bool) -> (picture: CGImage, scale: CGFloat)? {
        #if canImport(UIKit)
        let screen = UITraitCollection.current.displayScale, scale = screen > 0 ? screen : 3
        #else
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        #endif
        let look = Look(icon: self, size: size, scale: scale, isChosen: isChosen)
        if let picture = Self.pictures[look] { return (picture, scale) }
        guard let picture = picture(size: size, scale: scale, isChosen: isChosen) else { return nil }
        Self.pictures[look] = picture
        return (picture, scale)
    }

    #if canImport(UIKit)
    /// In the tint of the view it is in.
    @MainActor public func image(size: CGFloat = Design.Size.icon, isChosen: Bool = false) -> UIImage? {
        shown(size: size, isChosen: isChosen).map { UIImage(cgImage: $0.picture, scale: $0.scale, orientation: .up).withRenderingMode(.alwaysTemplate) }
    }
    #elseif canImport(AppKit)
    /// In the colour of the place it is in, such as the menu bar.
    @MainActor public func image(size: CGFloat = Design.Size.icon, isChosen: Bool = false) -> NSImage? {
        shown(size: size, isChosen: isChosen).map {
            let image = NSImage(cgImage: $0.picture, size: NSSize(width: size, height: size))
            image.isTemplate = true
            return image
        }
    }
    #endif
}

@MainActor
extension Image {
    /// In the colour of the words around it. VoiceOver reads those, not the picture.
    public init(line icon: LineIcon, size: CGFloat = Design.Size.icon, isChosen: Bool = false) {
        guard let shown = icon.shown(size: size, isChosen: isChosen) else { self = Image(decorative: ""); return }
        self = Image(decorative: shown.picture, scale: shown.scale).renderingMode(.template)
    }
}

@MainActor
extension Label where Title == Text, Icon == Image {
    public init(_ title: String, line: LineIcon, size: CGFloat = Design.Size.icon, isChosen: Bool = false) {
        self.init { Text(title) } icon: { Image(line: line, size: size, isChosen: isChosen) }
    }
}

@MainActor
extension Button where Label == SwiftUI.Label<Text, Image> {
    public init(_ title: String, line: LineIcon, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, line: line) }
    }
}

/// Beside text that grows with the text size of the phone: so does this, but not its line.
public struct ScaledIcon: View {
    private let icon: LineIcon, isChosen: Bool
    @ScaledMetric private var size: CGFloat

    public init(_ icon: LineIcon, size: CGFloat = Design.Size.iconSmall, isChosen: Bool = false) {
        (self.icon, self.isChosen) = (icon, isChosen)
        _size = ScaledMetric(wrappedValue: size)
    }

    public var body: some View { Image(line: icon, size: size.rounded(), isChosen: isChosen) }
}

/// The check that something is done, drawn as with a pen.
public struct DrawnCheck: View {
    @ScaledMetric private var size: CGFloat = Design.Size.iconSmall
    @State private var drawn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public var body: some View {
        Lines(icon: .check)
            .trim(from: 0, to: reduceMotion ? 1 : drawn)
            .stroke(style: StrokeStyle(lineWidth: Design.Size.iconStroke, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .onAppear { withAnimation(.easeOut(duration: 0.3).delay(0.05)) { drawn = 1 } }
            .accessibilityHidden(true)
    }

    private struct Lines: Shape {
        let icon: LineIcon
        func path(in rect: CGRect) -> Path { Path(icon.path(in: min(rect.width, rect.height))) }
    }
}

/// An icon that becomes another: one goes back into its middle, and the other grows out of there.
public struct ChangingIcon: View {
    private let icon: LineIcon, size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ icon: LineIcon, size: CGFloat = Design.Size.icon) { (self.icon, self.size) = (icon, size) }

    public var body: some View {
        ZStack {
            Image(line: icon, size: size).id(icon).transition(reduceMotion ? .identity : .scale(scale: 0.01))
        }
        .frame(width: size, height: size)
        .animation(.spring(duration: 0.3, bounce: 0.2), value: icon)
    }
}
