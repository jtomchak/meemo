import AppKit
import XCTest
@testable import Meemo

final class ClipboardTests: XCTestCase {
    @MainActor
    func testCopyReplacesPriorPasteboardContent() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("meemo-clipboard-tests"))
        pasteboard.clearContents()
        pasteboard.setString("old clipboard content", forType: .string)

        Insertion.copy("😀", to: pasteboard)

        XCTAssertEqual(pasteboard.string(forType: .string), "😀")
        pasteboard.releaseGlobally()
    }

    @MainActor
    func testCopyHandlesMultiScalarEmojiAndSkinTones() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("meemo-clipboard-tests"))
        pasteboard.clearContents()

        // ZWJ sequence and a skin-tone variant must survive the round trip.
        Insertion.copy("👨‍👩‍👧‍👦", to: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "👨‍👩‍👧‍👦")

        Insertion.copy("👍🏾", to: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "👍🏾")
        pasteboard.releaseGlobally()
    }

    @MainActor
    func testCopyClearsNonStringContent() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("meemo-clipboard-tests"))
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString("https://example.com", forType: .URL)
        pasteboard.writeObjects([item])

        Insertion.copy("🫠", to: pasteboard)

        XCTAssertEqual(pasteboard.string(forType: .string), "🫠")
        XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
        pasteboard.releaseGlobally()
    }
}
