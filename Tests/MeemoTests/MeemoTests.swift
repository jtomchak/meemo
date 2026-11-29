import XCTest
@testable import MeemoCore

final class DatasetTests: XCTestCase {
    let dataset = MeemoData.load()!

    func testDatasetShape() {
        XCTAssertGreaterThan(dataset.emoji.count, 1800, "expected a modern full emoji set")
        XCTAssertEqual(dataset.groups.count, 9, "groups: \(dataset.groups)")
        XCTAssertEqual(Set(dataset.groups), [
            "Smileys & Emotion", "People & Body", "Animals & Nature", "Food & Drink",
            "Travel & Places", "Activities", "Objects", "Symbols", "Flags",
        ])
        XCTAssertEqual(Set(dataset.emoji.map(\.c)).count, dataset.emoji.count, "emoji must be unique")
        for rec in dataset.emoji {
            XCTAssertFalse(rec.c.isEmpty)
            XCTAssertFalse(rec.n.isEmpty)
            XCTAssertTrue(rec.g >= 0 && rec.g < dataset.groups.count)
        }
    }

    func testSkinToneVariants() {
        let byChar = Dictionary(uniqueKeysWithValues: dataset.emoji.map { ($0.c, $0) })
        let thumbs = byChar["👍"]!
        XCTAssertEqual(thumbs.t, ["👍🏻", "👍🏼", "👍🏽", "👍🏾", "👍🏿"])
        XCTAssertNil(byChar["😀"]!.t, "grinning face has no skin tone variants")
        let bases = dataset.emoji.filter { $0.t != nil }
        XCTAssertGreaterThan(bases.count, 250)
        for rec in bases {
            // Single-person emoji get 5 tone variants; couples get 5×5 = 25.
            XCTAssertTrue(rec.t!.count == 5 || rec.t!.count == 25,
                          "\(rec.c) had \(rec.t!.count) variants")
        }
    }

    func testWellKnownEntries() {
        let byChar = Dictionary(uniqueKeysWithValues: dataset.emoji.map { ($0.c, $0) })
        XCTAssertEqual(byChar["😀"]!.n, "grinning face")
        XCTAssertTrue(byChar["💩"]!.k.contains("poop") || byChar["💩"]!.s.contains("poop"))
        XCTAssertEqual(byChar["😀"]!.v, "1.0")
    }
}

final class SearchTests: XCTestCase {
    let search = EmojiSearch(dataset: MeemoData.load()!)

    func testShortNamePrefixRanksFirst() {
        let hits = search.search("grin")
        XCTAssertEqual(hits.first?.c, "😀")
    }

    func testKeywordMatch() {
        let hits = search.search("poop")
        XCTAssertTrue(hits.prefix(3).contains { $0.c == "💩" })
    }

    func testCompoundShortName() {
        let hits = search.search("thumbs")
        XCTAssertTrue(hits.prefix(2).contains { $0.c == "👍" })
    }

    func testFuzzySubsequence() {
        let hits = search.search("glb")
        XCTAssertTrue(hits.contains { $0.c == "🌍" }, "expected globe via fuzzy match")
    }

    func testUsageBoost() {
        let plain = search.search("smile", limit: 5)
        let boosted = search.search("smile", usage: ["😄": 150], limit: 5)
        XCTAssertEqual(boosted.first?.c, "😄")
        XCTAssertEqual(boosted.first?.c, "😄")
        XCTAssertNotEqual(plain.first?.c, boosted.first?.c)
    }

    func testEmptyQuery() {
        XCTAssertTrue(search.search("").isEmpty)
        XCTAssertTrue(search.search("   ").isEmpty)
    }
}
