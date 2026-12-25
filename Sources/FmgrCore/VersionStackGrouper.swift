import Foundation

public struct VersionKey: Hashable, Sendable {
    public let base: String
    public let ext: String

    public init(base: String, ext: String) {
        self.base = base
        self.ext = ext
    }
}

public struct ParsedVersion: Equatable, Sendable {
    public let key: VersionKey
    public let version: Int

    public init(key: VersionKey, version: Int) {
        self.key = key
        self.version = version
    }
}

public struct VersionGroupResult: Equatable, Sendable {
    public let visibleEntries: [FileEntry]
    public let foldedCountByPath: [String: Int]
    public let expandedPaths: Set<String>
    public let totalFoldedCount: Int

    public init(
        visibleEntries: [FileEntry],
        foldedCountByPath: [String: Int],
        expandedPaths: Set<String> = [],
        totalFoldedCount: Int
    ) {
        self.visibleEntries = visibleEntries
        self.foldedCountByPath = foldedCountByPath
        self.expandedPaths = expandedPaths
        self.totalFoldedCount = totalFoldedCount
    }
}

/// Groups sibling versioned files (`report_v01.docx`, `report_v02.docx`) under the latest version.
public enum VersionStackGrouper {
    private static let versionSuffixRegex = try! NSRegularExpression(pattern: "^(.+?)([_\\-\\s]+[vV](\\d+))$")

    public static func canonicalPathKey(_ path: String) -> String {
        DirectoryHistory.normalize(path).precomposedStringWithCanonicalMapping
    }

    public static func parseVersion(for name: String, isTraversableDirectory: Bool) -> ParsedVersion? {
        guard !isTraversableDirectory, !SidecarAndLockFilter.isOfficeLockFile(name: name) else {
            return nil
        }
        let (stem, ext) = splitName(name)
        let nsRange = NSRange(stem.startIndex..<stem.endIndex, in: stem)
        guard let match = versionSuffixRegex.firstMatch(in: stem, range: nsRange),
              let baseRange = Range(match.range(at: 1), in: stem),
              let digitRange = Range(match.range(at: 3), in: stem),
              let version = Int(stem[digitRange]) else {
            return nil
        }
        let baseStem = stem[baseRange].trimmingCharacters(in: .whitespaces)
        guard !baseStem.isEmpty else { return nil }
        let key = VersionKey(
            base: baseStem.precomposedStringWithCanonicalMapping.lowercased(),
            ext: ext.precomposedStringWithCanonicalMapping.lowercased()
        )
        return ParsedVersion(key: key, version: version)
    }

    public static func fold(
        _ entries: [FileEntry],
        foldOlderVersions: Bool,
        expandedKeys: Set<VersionKey> = []
    ) -> VersionGroupResult {
        guard foldOlderVersions else {
            return VersionGroupResult(visibleEntries: entries, foldedCountByPath: [:], totalFoldedCount: 0)
        }

        var grouped: [VersionKey: [(index: Int, entry: FileEntry, version: Int)]] = [:]
        for (idx, entry) in entries.enumerated() {
            if let parsed = parseVersion(for: entry.name, isTraversableDirectory: entry.isTraversableDirectory) {
                grouped[parsed.key, default: []].append((idx, entry, parsed.version))
            }
        }

        var hiddenIndices = Set<Int>()
        var foldedCounts: [String: Int] = [:]
        var expandedPaths = Set<String>()

        for (key, members) in grouped where members.count >= 2 {
            guard let winner = members.max(by: { lhs, rhs in
                if lhs.version != rhs.version { return lhs.version < rhs.version }
                let lm = lhs.entry.modifiedAt ?? .distantPast
                let rm = rhs.entry.modifiedAt ?? .distantPast
                if lm != rm { return lm < rm }
                return lhs.entry.name.localizedStandardCompare(rhs.entry.name) == .orderedAscending
            }) else { continue }

            let winnerKey = canonicalPathKey(winner.entry.path)
            if expandedKeys.contains(key) {
                expandedPaths.insert(winnerKey)
                continue
            }
            for member in members where member.index != winner.index {
                hiddenIndices.insert(member.index)
            }
            foldedCounts[winnerKey] = members.count - 1
        }

        let visible = entries.enumerated().compactMap { hiddenIndices.contains($0.offset) ? nil : $0.element }
        let total = foldedCounts.values.reduce(0, +)
        return VersionGroupResult(
            visibleEntries: visible,
            foldedCountByPath: foldedCounts,
            expandedPaths: expandedPaths,
            totalFoldedCount: total
        )
    }

    private static func splitName(_ name: String) -> (stem: String, ext: String) {
        if name.hasPrefix(".") && !name.dropFirst().contains(".") { return (name, "") }
        let ns = name as NSString
        let ext = ns.pathExtension
        return ext.isEmpty ? (name, "") : (ns.deletingPathExtension, ext)
    }
}
