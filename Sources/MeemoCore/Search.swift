import Foundation

/// In-memory emoji search index. Rocket used SQLite (FMDB) because it also served
/// snippets, GIFs, and multiple languages; for emoji-only we keep everything in memory,
/// which is both faster than disk round-trips and trivially testable.
public struct EmojiSearch: Sendable {
    private struct Doc: Sendable {
        let record: EmojiRecord
        let short: String
        let tokens: [String]
    }

    private let docs: [Doc]

    public init(dataset: Dataset) {
        docs = dataset.emoji.map { rec in
            var tokens = rec.k.map { $0.lowercased() }
            let nameWords = rec.n.lowercased()
                .split { $0.isWhitespace || $0 == "," || $0 == ":" || $0 == "-" }
                .map(String.init)
            tokens.append(contentsOf: nameWords)
            let short = rec.s.lowercased()
            if !short.isEmpty { tokens.append(short) }
            return Doc(record: rec, short: short, tokens: tokens)
        }
    }

    /// Ranked search results. Score tiers:
    ///   1000  exact short name ("grin" -> grin)
    ///    900  short name prefix
    ///    500  any token prefix (keyword or name word)
    ///    300  substring
    ///   ~200  subsequence (fuzzy), better with longer contiguous runs
    /// Usage counts add up to +150 so frequently used emoji float up.
    public func search(_ raw: String, usage: [String: Int] = [:], limit: Int = 128) -> [EmojiRecord] {
        let q = raw.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }

        var hits: [(record: EmojiRecord, score: Int)] = []
        for doc in docs {
            var score = 0
            if doc.short == q {
                score = 1000
            } else if doc.short.hasPrefix(q) {
                score = 900
            }
            if score == 0 {
                var best = 0
                for tok in doc.tokens {
                    if tok.hasPrefix(q) {
                        best = max(best, 500)
                    } else if tok.contains(q) {
                        best = max(best, 300)
                    } else if let f = fuzzyScore(tok, q) {
                        best = max(best, f)
                    }
                }
                score = best
            }
            if score > 0 {
                score += min(usage[doc.record.c] ?? 0, 150)
                hits.append((doc.record, score))
            }
        }
        hits.sort { $0.score == $1.score ? $0.record.o < $1.record.o : $0.score > $1.score }
        return hits.prefix(limit).map(\.record)
    }

    /// Subsequence match score: max ~200 so fuzzy never outranks a substring hit.
    private func fuzzyScore(_ token: String, _ q: String) -> Int? {
        guard q.count >= 2, token.count >= q.count else { return nil }
        var index = token.startIndex
        var streak = 0
        var maxStreak = 0
        for ch in q {
            var found = false
            while index < token.endIndex {
                if token[index] == ch {
                    found = true
                    streak += 1
                    maxStreak = max(maxStreak, streak)
                    token.formIndex(after: &index)
                    break
                } else {
                    streak = 0
                    token.formIndex(after: &index)
                }
            }
            if !found { return nil }
        }
        let gaps = token.count - q.count
        return max(60, 150 + maxStreak * 10 - gaps * 5)
    }
}
