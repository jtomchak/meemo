import Foundation
import Observation
import os
import MeemoCore

/// Single source of truth for the picker: persistent settings, usage stats,
/// and transient picker state (query / selection / category).
/// Rocket split this across SQLite + UserDefaults; emoji-only fits comfortably in memory.
@MainActor
@Observable
final class EmojiStore {
    let dataset: Dataset
    private let index: EmojiSearch
    private let byChar: [String: EmojiRecord]
    private let byGroup: [Int: [EmojiRecord]]

    // MARK: Persistent settings

    var trigger: TriggerKey {
        didSet {
            guard trigger != oldValue else { return }
            if let data = try? JSONEncoder().encode(trigger) {
                UserDefaults.standard.set(data, forKey: Keys.triggerKey)
            }
            // Keep the legacy key meaningful for older builds.
            if let character = trigger.character {
                UserDefaults.standard.set(character, forKey: Keys.trigger)
            }
            onTriggerChange?(trigger)
        }
    }
    /// -1 = keep original, 0...4 = light...dark
    var defaultSkinTone: Int {
        didSet { UserDefaults.standard.set(defaultSkinTone, forKey: Keys.skinTone) }
    }
    var onTriggerChange: ((TriggerKey) -> Void)?
    var onSuppressionChange: ((Set<String>) -> Void)?

    /// Bundle IDs the trigger is suppressed in (Rocket's `deactivated-apps`),
    /// mapped to display names for the menu UI.
    private(set) var suppressedApps: [String: String] = [:]

    // MARK: Usage stats

    private(set) var recents: [String] = []
    private(set) var usage: [String: Int] = [:]

    // MARK: Transient picker state

    var query: String = "" { didSet { selectedOffset = 0 } }
    var selectedOffset = 0
    /// 0 = Recents, 1... = dataset group index + 1
    var categoryIndex = 0

    private enum Keys {
        static let trigger = "meemo.trigger"
        static let triggerKey = "meemo.trigger-key"
        static let skinTone = "meemo.skin-tone"
        static let recents = "meemo.recents"
        static let usage = "meemo.usage"
        static let suppressedApps = "meemo.suppressed-apps"
    }

    init() {
        guard let loaded = MeemoData.load() else {
            fatalError("Meemo: emoji dataset missing from bundle — run scripts/make_emoji_json.py")
        }
        dataset = loaded
        Logger(subsystem: "com.meemo.emoji", category: "store")
            .info("dataset loaded: \(loaded.emoji.count, privacy: .public) emoji in \(loaded.groups.count, privacy: .public) groups")
        index = EmojiSearch(dataset: loaded)
        byChar = Dictionary(uniqueKeysWithValues: loaded.emoji.map { ($0.c, $0) })
        var groups: [Int: [EmojiRecord]] = [:]
        for rec in loaded.emoji { groups[rec.g, default: []].append(rec) }
        byGroup = groups

        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Keys.triggerKey),
           let saved = try? JSONDecoder().decode(TriggerKey.self, from: data) {
            trigger = saved
        } else {
            trigger = .character(defaults.string(forKey: Keys.trigger) ?? ":")
        }
        defaultSkinTone = defaults.object(forKey: Keys.skinTone) as? Int ?? -1
        recents = defaults.stringArray(forKey: Keys.recents) ?? []
        usage = defaults.dictionary(forKey: Keys.usage) as? [String: Int] ?? [:]
        suppressedApps = defaults.dictionary(forKey: Keys.suppressedApps) as? [String: String] ?? [:]
    }

    // MARK: App suppression

    func isSuppressed(bundleID: String) -> Bool {
        suppressedApps[bundleID] != nil
    }

    func setSuppressed(_ bundleID: String, name: String, suppressed: Bool) {
        if suppressed {
            suppressedApps[bundleID] = name
        } else {
            suppressedApps.removeValue(forKey: bundleID)
        }
        UserDefaults.standard.set(suppressedApps, forKey: Keys.suppressedApps)
        onSuppressionChange?(Set(suppressedApps.keys))
    }

    // MARK: Derived state

    var currentResults: [EmojiRecord] {
        if !query.isEmpty {
            return index.search(query, usage: usage, limit: 256)
        }
        if categoryIndex == 0 {
            return recents.compactMap { byChar[$0] }
        }
        return byGroup[categoryIndex - 1] ?? []
    }

    func record(for char: String) -> EmojiRecord? { byChar[char] }

    // MARK: Mutations

    func bump(_ char: String) {
        usage[char, default: 0] += 1
        recents.removeAll { $0 == char }
        recents.insert(char, at: 0)
        if recents.count > 32 { recents.removeLast(recents.count - 32) }
        UserDefaults.standard.set(recents, forKey: Keys.recents)
        UserDefaults.standard.set(usage, forKey: Keys.usage)
    }

    /// Apply the user's preferred skin tone if this emoji supports it.
    func applySkinTone(to char: String) -> String {
        guard defaultSkinTone >= 0,
              let rec = byChar[char],
              let tones = rec.t,
              tones.indices.contains(defaultSkinTone) else { return char }
        return tones[defaultSkinTone]
    }

    func moveSelection(_ delta: Int) {
        let count = currentResults.count
        guard count > 0 else { return }
        selectedOffset = ((selectedOffset + delta) % count + count) % count
    }

    func resetPickerState() {
        query = ""
        selectedOffset = 0
    }
}
