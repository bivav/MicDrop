import CoreGraphics
import Foundation
import Testing
@testable import DictationCore
#if canImport(AppKit)
import AppKit
#endif

/// A line of 1.4 at any size, and only what is chosen is filled.
struct LineIconTests {
    /// How much ink is on each point, from 0 to 1, row by row.
    private struct Ink {
        let side: Int, scale: CGFloat
        private(set) var values: [CGFloat]

        init(side: Int, scale: CGFloat, _ draw: (CGContext) -> Void) {
            (self.side, self.scale) = (side, scale)
            var bytes = [UInt8](repeating: 0, count: side * side * 4)
            bytes.withUnsafeMutableBytes {
                let context = CGContext(data: $0.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                draw(context)
            }
            values = stride(from: 3, to: bytes.count, by: 4).map { CGFloat(bytes[$0]) / 255 }
        }

        init(_ icon: LineIcon, size: CGFloat, scale: CGFloat = 4, isChosen: Bool = false) {
            let side = Int(size * scale)
            self.init(side: side, scale: scale) {
                $0.translateBy(x: 0, y: CGFloat(side))
                $0.scaleBy(x: scale, y: -scale)
                icon.draw(in: $0, size: size, isChosen: isChosen)
            }
        }

        var sum: CGFloat { values.reduce(0, +) / (scale * scale) }
        func row(at y: CGFloat) -> ArraySlice<CGFloat> { let row = Int(y * scale); return values[row * side..<(row + 1) * side] }
        var edge: CGFloat {
            (0..<side).map { max(values[$0], values[(side - 1) * side + $0], values[$0 * side], values[$0 * side + side - 1]) }.max() ?? 0
        }
    }

    @Test func theLineIsThin() { #expect(Design.Size.iconStroke == 1.4) }

    /// The two lines in the bin stand straight up: what a row across them holds is as wide as they are.
    @Test(arguments: [13, 16, 18, 20, 24, 32, 48, 56, 64] as [CGFloat])
    func itIsAsWideAtEverySize(size: CGFloat) {
        let scale: CGFloat = 8, unit = size * scale / 24
        let row = Ink(.trash2, size: size, scale: scale).row(at: size * 14 / 24)
        let both: CGFloat = row.dropFirst(Int(7.5 * unit)).prefix(Int(9 * unit)).reduce(0, +)
        let width = both / 2 / scale
        #expect(abs(width - 1.4) < 0.03)
    }

    @Test(arguments: LineIcon.allCases)
    func nothingOfItIsCutOff(icon: LineIcon) {
        for size in [14, 16, 20, 24, 56] as [CGFloat] {
            #expect(Ink(icon, size: size).edge < 0.02, "\(icon) at \(size)")
            if icon.canBeChosen { #expect(Ink(icon, size: size, isChosen: true).edge < 0.02, "\(icon) at \(size), chosen") }
        }
    }

    @Test(arguments: LineIcon.allCases.filter(\.canBeChosen))
    func onlyTheChosenOneIsFilled(icon: LineIcon) {
        let line = Ink(icon, size: 24), chosen = Ink(icon, size: 24, isChosen: true)
        #expect(chosen.sum > 1.3 * line.sum)
        // A star that is chosen isn't larger than one that isn't
        let all = icon.path(in: 24).boundingBoxOfPath.insetBy(dx: -0.8, dy: -0.8)
        for (i, value) in chosen.values.enumerated() where value > 0.5 {
            let point = CGPoint(x: (CGFloat(i % chosen.side) + 0.5) / 4, y: (CGFloat(i / chosen.side) + 0.5) / 4)
            #expect(all.contains(point))
        }
    }

    #if canImport(AppKit)
    /// The generator turns arcs into curves. What macOS makes of Lucide's own file is the same.
    @Test func theyAreLucides() throws {
        struct File: Decodable { struct Icon: Decodable { let svg: String }; let icons: [String: Icon] }
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: root.appendingPathComponent("shared/design/icons.json")))
        #expect(Set(file.icons.keys) == Set(LineIcon.allCases.map(\.rawValue)))
        for icon in LineIcon.allCases {
            let svg = "<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='#000' stroke-width='1.4' "
                + "stroke-linecap='round' stroke-linejoin='round'>" + file.icons[icon.rawValue]!.svg.replacingOccurrences(of: "currentColor", with: "#000") + "</svg>"
            let image = try #require(NSImage(data: Data(svg.utf8)))
            let theirs = Ink(side: 192, scale: 8) {
                NSGraphicsContext.current = NSGraphicsContext(cgContext: $0, flipped: false)
                image.draw(in: NSRect(x: 0, y: 0, width: 192, height: 192))
                NSGraphicsContext.current = nil
            }
            let ours = Ink(icon, size: 24, scale: 8)
            let apart = zip(ours.values, theirs.values).filter { abs($0 - $1) > 0.5 }.count
            #expect(theirs.sum > 5, "\(icon) was not drawn")
            #expect(apart < 12, "\(icon): \(apart) points differ")
        }
    }
    #endif
}
