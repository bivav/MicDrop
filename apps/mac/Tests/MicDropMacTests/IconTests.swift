import AppKit
import DictationCore
import Testing
@testable import MicDropMac

@MainActor
struct IconTests {
    private func ink(_ image: NSImage?) throws -> Int {
        let picture = NSBitmapImageRep(cgImage: try #require(image?.cgImage(forProposedRect: nil, context: nil, hints: nil)))
        return (0..<picture.pixelsWide * picture.pixelsHigh).filter {
            picture.colorAt(x: $0 % picture.pixelsWide, y: $0 / picture.pixelsWide)?.alphaComponent ?? 0 > 0.5
        }.count
    }

    /// Black or white in the menu bar, as macOS likes.
    @Test func theyTakeTheColourOfTheirPlace() throws {
        for icon in LineIcon.allCases {
            let image = try #require(icon.image())
            #expect(image.isTemplate)
            #expect(image.size == NSSize(width: Design.Size.icon, height: Design.Size.icon))
        }
    }

    @Test func theMicrophoneIsFilledWhileItListens() throws {
        #expect(AppController.icon(works: true, listens: false) == (.mic, false))
        #expect(AppController.icon(works: true, listens: true) == (.mic, true))
        #expect(AppController.icon(works: false, listens: true) == (.triangleAlert, false))
        #expect(try ink(LineIcon.mic.image(isChosen: true)) > ink(LineIcon.mic.image()) * 5 / 4)
    }
}
