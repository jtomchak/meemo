import Foundation
import XCTest
import MeemoCore

final class TriggerKeyTests: XCTestCase {
    // MARK: Matching

    func testCharacterTriggerMatchesTypedCharacterIncludingShift() {
        let colon = TriggerKey.character(":")
        XCTAssertTrue(colon.matches(keyCode: 41, modifiers: [.shift], characters: ":"))
        XCTAssertFalse(colon.matches(keyCode: 41, modifiers: [], characters: ";"))
    }

    func testCharacterTriggerIgnoresChords() {
        let colon = TriggerKey.character(":")
        for mods: TriggerModifiers in [[.command, .shift], [.control, .shift], [.option, .shift]] {
            XCTAssertFalse(colon.matches(keyCode: 41, modifiers: mods, characters: ":"), "\(mods)")
        }
    }

    func testShortcutMatchesExactKeyCodeAndModifiers() {
        let cmdColon = TriggerKey.shortcut(keyCode: 41, modifiers: [.command, .shift], label: "⌘:")
        XCTAssertTrue(cmdColon.matches(keyCode: 41, modifiers: [.command, .shift], characters: ";"))
        XCTAssertFalse(cmdColon.matches(keyCode: 41, modifiers: [.shift], characters: ":"), "plain colon")
        XCTAssertFalse(cmdColon.matches(keyCode: 41, modifiers: [.command], characters: ";"), "⌘;")
        XCTAssertFalse(cmdColon.matches(keyCode: 41, modifiers: [.command, .shift, .option], characters: ";"), "extra modifier")
        XCTAssertFalse(cmdColon.matches(keyCode: 39, modifiers: [.command, .shift], characters: "\""), "other key")
    }

    // MARK: Recording

    func testRecordingCommandColon() {
        let key = TriggerKey.recorded(keyCode: 41, modifiers: [.command, .shift], characters: ":")
        XCTAssertEqual(key, .shortcut(keyCode: 41, modifiers: [.command, .shift], label: "⌘:"))
    }

    func testRecordingLetterChordShowsShiftAndUppercases() {
        XCTAssertEqual(
            TriggerKey.recorded(keyCode: 14, modifiers: [.control, .option], characters: "e")?.displayName,
            "⌃⌥E"
        )
        XCTAssertEqual(
            TriggerKey.recorded(keyCode: 14, modifiers: [.command, .shift], characters: "E")?.displayName,
            "⇧⌘E"
        )
    }

    func testRecordingSpecialKeys() {
        XCTAssertEqual(TriggerKey.recorded(keyCode: 105, modifiers: [], characters: "\u{F710}")?.displayName, "F13")
        XCTAssertEqual(TriggerKey.recorded(keyCode: 49, modifiers: [.control], characters: " ")?.displayName, "⌃Space")
        XCTAssertEqual(TriggerKey.recorded(keyCode: 53, modifiers: [.option], characters: "\u{1B}")?.displayName, "⌥⎋")
    }

    func testRecordingPlainSymbolKeepsTypedCharacterSemantics() {
        XCTAssertEqual(TriggerKey.recorded(keyCode: 41, modifiers: [.shift], characters: ":"), .character(":"))
        XCTAssertEqual(TriggerKey.recorded(keyCode: 10, modifiers: [], characters: "§"), .character("§"))
    }

    func testRecordingRefusesKeysThatHijackTyping() {
        let refused: [(UInt16, TriggerModifiers, String)] = [
            (0, [], "a"), (0, [.shift], "A"), (18, [], "1"), (49, [], " "),
            (36, [], "\r"), (48, [], "\t"), (51, [], "\u{7F}"), (53, [], "\u{1B}"),
            (123, [], "\u{F702}"), (123, [.shift], "\u{F702}"),
        ]
        for (code, mods, chars) in refused {
            XCTAssertNil(TriggerKey.recorded(keyCode: code, modifiers: mods, characters: chars), "\(code) \(mods)")
        }
    }

    // MARK: Persistence

    func testCodableRoundTrip() throws {
        for key in [TriggerKey.character(";"), .shortcut(keyCode: 41, modifiers: [.command, .shift], label: "⌘:")] {
            let data = try JSONEncoder().encode(key)
            XCTAssertEqual(try JSONDecoder().decode(TriggerKey.self, from: data), key)
        }
    }
}
