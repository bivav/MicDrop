import CoreGraphics
import Foundation

/// What `BoxWriter` asks the app in front, and does in its box. Tests have a pretend box.
@MainActor
protocol BoxHands {
    func landing(for place: Place) async -> (Place.Landing, needsSpace: Bool)
    func holds(_ text: String, in place: Place, patient: Bool) async -> Place?
    func holds(_ text: String, at start: Int, in place: Place, patient: Bool) async -> Bool
    func cursor(in place: Place) async -> CFRange?
    func select(_ text: String, at start: Int, in place: Place) async -> Bool
    func select(_ range: CFRange, in place: Place) async
    func isOpen(_ app: pid_t) -> Bool
    /// In place of what is selected.
    func write(_ text: String, in place: Place)
    func delete()
}

struct RealHands: BoxHands {
    let typer: Typer

    func landing(for place: Place) async -> (Place.Landing, needsSpace: Bool) { await ScreenReader.landing(for: place) }
    func holds(_ text: String, in place: Place, patient: Bool) async -> Place? { await ScreenReader.holds(text, in: place, patient: patient) }
    func holds(_ text: String, at start: Int, in place: Place, patient: Bool) async -> Bool { await ScreenReader.holds(text, at: start, in: place, patient: patient) }
    func cursor(in place: Place) async -> CFRange? { await ScreenReader.cursor(in: place) }
    func select(_ text: String, at start: Int, in place: Place) async -> Bool { await ScreenReader.select(text, at: start, in: place) }
    func select(_ range: CFRange, in place: Place) async { await ScreenReader.select(range, in: place) }
    func isOpen(_ app: pid_t) -> Bool { Place.isOpen(app) }
    func write(_ text: String, in place: Place) { if place.isWeb, !text.contains(where: \.isNewline) { Typer.write(text) } else { typer.type(text) } }
    func delete() { Typer.pressDelete() }
}
