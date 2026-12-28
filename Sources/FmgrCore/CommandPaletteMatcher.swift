import Foundation

/// Pure value model representing one runnable action inside the Command Palette (`⇧⌘P`).
public struct CommandPaletteItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let sectionPath: String
    public let shortcutDisplay: String
    public let isEnabled: Bool

    public init(
        id: String,
        title: String,
        sectionPath: String,
        shortcutDisplay: String = "",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.title = title
        self.sectionPath = sectionPath
        self.shortcutDisplay = shortcutDisplay
        self.isEnabled = isEnabled
    }
}

/// Ranks Command Palette items across `title` and `sectionPath` with Unicode-safe AND matching.
public enum CommandPaletteMatcher {
    public static func filter(items: [CommandPaletteItem], query: String) -> [CommandPaletteItem] {
        let tokens = query
            .precomposedStringWithCanonicalMapping
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)

        guard !tokens.isEmpty else {
            return items.enumerated()
                .sorted { lhs, rhs in
                    if lhs.element.isEnabled != rhs.element.isEnabled {
                        return lhs.element.isEnabled && !rhs.element.isEnabled
                    }
                    return lhs.offset < rhs.offset
                }
                .map(\.element)
        }

        var ranked: [(item: CommandPaletteItem, score: Int, index: Int)] = []
        ranked.reserveCapacity(items.count)

        for (index, item) in items.enumerated() {
            let normTitle = item.title.precomposedStringWithCanonicalMapping.lowercased()
            let normSection = item.sectionPath.precomposedStringWithCanonicalMapping.lowercased()
            guard let score = matchAllTokens(tokens, title: normTitle, rawTitle: item.title, section: normSection, rawSection: item.sectionPath) else {
                continue
            }
            ranked.append((item, score, index))
        }

        return ranked
            .sorted { lhs, rhs in
                if lhs.item.isEnabled != rhs.item.isEnabled {
                    return lhs.item.isEnabled && !rhs.item.isEnabled
                }
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                return lhs.index < rhs.index
            }
            .map(\.item)
    }

    private static func matchAllTokens(
        _ tokens: [String],
        title: String,
        rawTitle: String,
        section: String,
        rawSection: String
    ) -> Int? {
        var total = 0
        let rawChars = Array(rawTitle.precomposedStringWithCanonicalMapping)
        let titleChars = Array(title)
        for token in tokens {
            guard let tokenScore = scoreToken(token, title: title, titleChars: titleChars, rawChars: rawChars, section: section, rawSection: rawSection) else {
                return nil
            }
            total += tokenScore
        }
        return total
    }

    private static func scoreToken(
        _ token: String,
        title: String,
        titleChars: [Character],
        rawChars: [Character],
        section: String,
        rawSection: String
    ) -> Int? {
        if title == token {
            return 1_000
        }
        if title.hasPrefix(token) {
            return 800 - min(title.count - token.count, 50)
        }
        if containsAtWordBoundary(token: token, titleChars: titleChars, rawChars: rawChars) {
            return 650 - min(title.count - token.count, 50)
        }
        if title.contains(token) {
            return 500 - min(title.count - token.count, 50)
        }
        let sectionChars = Array(section)
        let rawSectionChars = Array(rawSection.precomposedStringWithCanonicalMapping)
        if section.hasPrefix(token) || containsAtWordBoundary(token: token, titleChars: sectionChars, rawChars: rawSectionChars) {
            return 380 - min(section.count - token.count, 40)
        }
        if section.contains(token) {
            return 310 - min(section.count - token.count, 40)
        }
        if let fuzzy = FuzzyMatcher.score(query: token, candidate: title) {
            return 150 + min(max(fuzzy.score, 0), 100)
        }
        if FuzzyMatcher.score(query: token, candidate: section) != nil {
            return 40
        }
        return nil
    }

    private static func containsAtWordBoundary(
        token: String,
        titleChars: [Character],
        rawChars: [Character]
    ) -> Bool {
        let tokenChars = Array(token)
        guard !tokenChars.isEmpty, tokenChars.count <= titleChars.count else { return false }
        let limit = titleChars.count - tokenChars.count
        for start in 0...limit {
            guard isWordBoundary(at: start, rawChars: rawChars) else { continue }
            var matched = true
            for offset in 0..<tokenChars.count {
                if titleChars[start + offset] != tokenChars[offset] {
                    matched = false
                    break
                }
            }
            if matched { return true }
        }
        return false
    }

    private static func isWordBoundary(at index: Int, rawChars: [Character]) -> Bool {
        if index == 0 { return true }
        let prev = rawChars[index - 1]
        if prev.isWhitespace || prev == "-" || prev == "_" || prev == "/" || prev == "(" || prev == "." || prev == "→" {
            return true
        }
        return prev.isLowercase && rawChars[index].isUppercase
    }
}
