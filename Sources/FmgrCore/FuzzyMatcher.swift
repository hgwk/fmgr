import Foundation

public struct FuzzyMatch: Equatable, Sendable {
    public let score: Int
    public let matchedIndices: [Int]

    public init(score: Int, matchedIndices: [Int]) {
        self.score = score
        self.matchedIndices = matchedIndices
    }
}

public enum FuzzyMatcher {
    /// Scores how well `query` matches `candidate` as a case-insensitive subsequence.
    /// Rewards consecutive hits, word boundaries, and matches inside the final path segment.
    public static func score(query: String, candidate: String) -> FuzzyMatch? {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            return FuzzyMatch(score: 0, matchedIndices: [])
        }
        let qChars = Array(trimmedQuery.lowercased())
        let cOrig = Array(candidate)
        let cChars = Array(candidate.lowercased())
        guard qChars.count <= cChars.count else { return nil }

        let lastSlash = cChars.lastIndex(of: "/") ?? -1
        let basenameStart = lastSlash + 1

        // Prefer matching inside the basename when possible so "fmgr" ranks ".../fmgr" above "/f/.../n/.../d/.../r".
        if basenameStart > 0 && basenameStart < cChars.count,
           let baseMatch = matchRange(
               query: qChars,
               candidate: cChars,
               original: cOrig,
               startOffset: basenameStart
           ) {
            let bonus = (basenameStart > 0 ? 40 : 0) + exactBonus(qChars, Array(cChars[basenameStart...]))
            return FuzzyMatch(score: baseMatch.score + bonus, matchedIndices: baseMatch.matchedIndices)
        }

        guard let fullMatch = matchRange(
            query: qChars,
            candidate: cChars,
            original: cOrig,
            startOffset: 0
        ) else {
            return nil
        }
        let bonus = exactBonus(qChars, cChars)
        return FuzzyMatch(score: fullMatch.score + bonus, matchedIndices: fullMatch.matchedIndices)
    }

    private static func matchRange(
        query: [Character],
        candidate: [Character],
        original: [Character],
        startOffset: Int
    ) -> FuzzyMatch? {
        var matched: [Int] = []
        matched.reserveCapacity(query.count)

        var score = 0
        var searchIndex = startOffset
        var previousMatch = -2

        for q in query {
            var foundIndex: Int?
            // Prefer word-boundary hit when scanning forward.
            var firstFallback: Int?
            for idx in searchIndex..<candidate.count where candidate[idx] == q {
                if firstFallback == nil {
                    firstFallback = idx
                }
                if idx == previousMatch + 1 || isBoundary(at: idx, in: original) {
                    foundIndex = idx
                    break
                }
            }
            guard let matchIndex = foundIndex ?? firstFallback else {
                return nil
            }
            matched.append(matchIndex)
            score += 10
            if matchIndex == previousMatch + 1 {
                score += 16
            }
            if isBoundary(at: matchIndex, in: original) {
                score += 12
            }
            if matchIndex == startOffset {
                score += 10
            }
            if previousMatch >= 0 {
                let gap = matchIndex - previousMatch - 1
                score -= min(gap, 8)
            }
            previousMatch = matchIndex
            searchIndex = matchIndex + 1
        }

        let lengthPenalty = min(candidate.count - startOffset - query.count, 40) / 4
        return FuzzyMatch(score: score - lengthPenalty, matchedIndices: matched)
    }

    private static func isBoundary(at index: Int, in chars: [Character]) -> Bool {
        if index == 0 { return true }
        let prev = chars[index - 1]
        if prev == "/" || prev == "-" || prev == "_" || prev == " " || prev == "." {
            return true
        }
        return prev.isLowercase && chars[index].isUppercase
    }

    private static func exactBonus(_ query: [Character], _ target: [Character]) -> Int {
        if query == target { return 80 }
        let qStr = String(query)
        let tStr = String(target)
        if tStr.hasPrefix(qStr) { return 45 }
        if tStr.contains(qStr) { return 20 }
        return 0
    }
}
