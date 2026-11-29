import XCTest
import MeemoCore

final class TriggerBoundaryTests: XCTestCase {
    func testColonAfterLettersDoesNotInvoke() {
        for prefix in ["end", "the end", "café", "你好", "e\u{301}"] {
            XCTAssertFalse(TriggerBoundary.allowsInvocation(after: prefix), prefix)
        }
    }

    func testColonAfterNumbersDoesNotInvoke() {
        for prefix in ["10", "2026", "١٠", "１２"] {
            XCTAssertFalse(TriggerBoundary.allowsInvocation(after: prefix), prefix)
        }
    }

    func testStartOfFieldAndWhitespaceAllowInvocation() {
        for prefix in ["", " ", "end ", "\n", "\t"] {
            XCTAssertTrue(TriggerBoundary.allowsInvocation(after: prefix), prefix)
        }
    }

    func testPunctuationAndEmojiAllowInvocation() {
        for prefix in ["(", "—", "end:", "😀", "👨‍👩‍👦"] {
            XCTAssertTrue(TriggerBoundary.allowsInvocation(after: prefix), prefix)
        }
    }

    func testUnavailableCaretContextKeepsTriggerAvailable() {
        XCTAssertTrue(TriggerBoundary.allowsInvocation(after: nil))
    }
}
