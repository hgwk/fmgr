import Foundation

/// Accumulates typed characters until the user pauses for longer than `timeout`.
public struct TypeSelectBuffer: Sendable {
    public let timeout: TimeInterval
    private var text = ""
    private var lastInput: TimeInterval?

    public init(timeout: TimeInterval = 1.0) {
        self.timeout = timeout
    }

    /// Appends `text` and returns the full query typed so far.
    public mutating func append(_ text: String, now: TimeInterval) -> String {
        if let lastInput, now - lastInput > timeout { self.text = "" }
        self.text += text
        lastInput = now
        return self.text
    }

    public mutating func reset() {
        text = ""
        lastInput = nil
    }
}

/// Pure NFC-safe, case-insensitive filename prefix matching for keyboard type-select.
public enum TypeSelectMatcher {
    /// A longer query takes the current item if it still matches, otherwise the first match.
    /// One character, alone or repeated (`r`, `rr`), moves to the next match after `currentIndex` and wraps around;
    /// a name that literally starts with the repeated text (`aa.txt` for `aa`) is preferred over cycling.
    public static func matchIndex(names: [String], query: String, currentIndex: Int?) -> Int? {
        let folded = fold(query)
        guard let firstCharacter = folded.first, !names.isEmpty else { return nil }
        let foldedNames = names.map(fold)
        let current = currentIndex.flatMap { names.indices.contains($0) ? $0 : nil }

        if folded.count > 1 {
            if let current, foldedNames[current].hasPrefix(folded) { return current }
            if let first = foldedNames.firstIndex(where: { $0.hasPrefix(folded) }) { return first }
            guard folded.allSatisfy({ $0 == firstCharacter }) else { return nil }
        }

        let prefix = String(firstCharacter)
        let start = current.map { $0 + 1 } ?? 0
        return (0..<names.count).lazy
            .map { (start + $0) % names.count }
            .first { foldedNames[$0].hasPrefix(prefix) }
    }

    private static func fold(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil)
    }
}
