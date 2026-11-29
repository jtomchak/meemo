import AppKit
import SwiftUI
import XCTest
@testable import Meemo

final class PickerLayoutTests: XCTestCase {
    @MainActor
    func testPickerHasRoomForPaddedSidebarAndEightEmojiColumns() {
        let store = EmojiStore()
        store.categoryIndex = 1
        let view = NSHostingView(rootView: EmojiPickerView(
            store: store,
            actions: PickerActions(close: {}, insert: { _ in })
        ))
        // 96pt category rail + 1pt divider + 8 × 41pt cells + 20pt grid inset.
        XCTAssertGreaterThanOrEqual(view.fittingSize.width, 445)
        XCTAssertEqual(view.fittingSize.height, 470)
    }
}
