import XCTest
import MeemoCore

final class InputFocusSessionTests: XCTestCase {
    func testEscapeSuppressesCurrentInput() {
        var session = InputFocusSession<String>()
        session.focusChanged(to: "input-a")
        session.dismiss()
        XCTAssertTrue(session.isSuppressed)
    }

    func testRepeatedObservationOfSameInputDoesNotResetEscape() {
        var session = InputFocusSession<String>()
        session.focusChanged(to: "input-a")
        session.dismiss()
        session.focusChanged(to: "input-a")
        XCTAssertTrue(session.isSuppressed)
    }

    func testDifferentInputInSameAppIsNotSuppressed() {
        var session = InputFocusSession<String>()
        session.focusChanged(to: "input-a")
        session.dismiss()
        session.focusChanged(to: "input-b")
        XCTAssertFalse(session.isSuppressed)
        session.focusChanged(to: "input-a")
        XCTAssertFalse(session.isSuppressed)
    }

    func testBlurAndRefocusSameInputResetsEscape() {
        var session = InputFocusSession<String>()
        session.focusChanged(to: "input-a")
        session.dismiss()
        session.focusChanged(to: nil)
        session.focusChanged(to: "input-a")
        XCTAssertFalse(session.isSuppressed)
    }

    func testAppDeactivationEndsFocusSession() {
        var session = InputFocusSession<String>()
        session.focusChanged(to: "input-a")
        session.dismiss()
        session.end()
        session.focusChanged(to: "input-a")
        XCTAssertFalse(session.isSuppressed)
    }

    func testDismissalWithoutInputDoesNotSuppressLaterInput() {
        var session = InputFocusSession<String>()
        session.dismiss()
        session.focusChanged(to: "input-a")
        XCTAssertFalse(session.isSuppressed)
    }
}
