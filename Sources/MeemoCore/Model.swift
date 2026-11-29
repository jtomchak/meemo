import Foundation

/// A single browsable/searchable emoji entry.
public struct EmojiRecord: Codable, Hashable, Sendable, Identifiable {
    /// The emoji character(s) as a UTF-8 string, e.g. "😀".
    public let c: String
    /// Human readable name (CLDR en TTS name), e.g. "grinning face".
    public let n: String
    /// Short name for typeahead display, e.g. "grinning_face".
    public let s: String
    /// Search keywords from CLDR en annotations.
    public let k: [String]
    /// Index into `Dataset.groups`.
    public let g: Int
    /// Global sort order (Unicode emoji-test.txt ordering).
    public let o: Int
    /// Unicode Emoji version, e.g. "1.0".
    public let v: String?
    /// Skin tone variants, lightest to darkest, when this emoji is a skin-tone base.
    public let t: [String]?

    public var id: String { c }
}

/// The full emoji dataset, generated from unicode.org emoji-test.txt + CLDR annotations.
public struct Dataset: Codable, Sendable {
    public let groups: [String]
    public let emoji: [EmojiRecord]
}

public enum MeemoData {
    /// The MeemoCore resource bundle, so tests and the app share one dataset.
    public static let bundle: Bundle = .module

    public static func load(bundle: Bundle = MeemoData.bundle) -> Dataset? {
        guard let url = bundle.url(forResource: "emoji", withExtension: "json") else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Dataset.self, from: data)
    }
}
