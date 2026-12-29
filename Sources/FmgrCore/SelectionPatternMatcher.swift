import Foundation

/// Pure NFC-safe helpers for inverting selection and matching filenames by substring or simple glob.
public enum SelectionPatternMatcher {
    public static func canonicalPathKey(_ path: String) -> String {
        DirectoryHistory.normalize(path).precomposedStringWithCanonicalMapping
    }

    public static func invertedPaths(allPaths: [String], selectedPaths: Set<String>) -> [String] {
        let selectedKeys = Set(selectedPaths.map(canonicalPathKey))
        return allPaths.filter { !selectedKeys.contains(canonicalPathKey($0)) }
    }

    public static func matchingPaths(
        in namesAndPaths: [(name: String, path: String)],
        pattern: String
    ) -> [String] {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let normalizedPattern = trimmed.precomposedStringWithCanonicalMapping

        if normalizedPattern.contains("*") || normalizedPattern.contains("?") {
            guard let regex = compileGlobRegex(normalizedPattern) else { return [] }
            return namesAndPaths.compactMap { item in
                let name = item.name.precomposedStringWithCanonicalMapping
                let range = NSRange(name.startIndex..<name.endIndex, in: name)
                return regex.firstMatch(in: name, options: [], range: range) != nil ? item.path : nil
            }
        }

        return namesAndPaths.compactMap { item in
            let name = item.name.precomposedStringWithCanonicalMapping
            return name.range(of: normalizedPattern, options: [.caseInsensitive]) != nil ? item.path : nil
        }
    }

    private static func compileGlobRegex(_ glob: String) -> NSRegularExpression? {
        var regexPattern = "^"
        var lastWasStar = false
        for ch in glob {
            if ch == "*" {
                if !lastWasStar {
                    regexPattern += ".*"
                    lastWasStar = true
                }
            } else if ch == "?" {
                regexPattern += "."
                lastWasStar = false
            } else {
                regexPattern += NSRegularExpression.escapedPattern(for: String(ch))
                lastWasStar = false
            }
        }
        regexPattern += "$"
        return try? NSRegularExpression(
            pattern: regexPattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        )
    }
}
