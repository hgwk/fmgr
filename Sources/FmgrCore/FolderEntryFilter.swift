import Foundation

public enum FolderEntryFilter {
    /// Filters already-loaded entries without hitting disk.
    /// Empty queries preserve incoming order. Non-empty queries rank
    /// case-/diacritic-insensitive prefix matches, then substring matches, then fuzzy matches.
    /// `tag:red` keeps entries with a matching Finder tag, and a bare `tag:` keeps every tagged entry.
    public static func filter(_ entries: [FileEntry], query: String) -> [FileEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        if let tagText = FinderTags.searchText(in: trimmed) {
            return entries.filter { FinderTags.matches($0.tags, searchText: tagText) }
        }

        let compareOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        var ranked: [(tier: Int, score: Int, index: Int, entry: FileEntry)] = []
        ranked.reserveCapacity(min(entries.count, 64))

        for (index, entry) in entries.enumerated() {
            if let range = entry.name.range(of: trimmed, options: compareOptions) {
                let tier = range.lowerBound == entry.name.startIndex ? 2 : 1
                ranked.append((tier: tier, score: 0, index: index, entry: entry))
            } else if let match = FuzzyMatcher.score(query: trimmed, candidate: entry.name) {
                ranked.append((tier: 0, score: match.score, index: index, entry: entry))
            }
        }

        ranked.sort { lhs, rhs in
            if lhs.tier != rhs.tier { return lhs.tier > rhs.tier }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.index < rhs.index
        }
        return ranked.map(\.entry)
    }
}
