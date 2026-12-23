import Foundation

public struct VisitEntry: Codable, Equatable, Sendable {
    public let path: String
    public var count: Int
    public var lastVisitedAt: Date

    public init(path: String, count: Int = 1, lastVisitedAt: Date = Date()) {
        self.path = DirectoryHistory.normalize(path)
        self.count = max(1, count)
        self.lastVisitedAt = lastVisitedAt
    }
}

public struct JumpCandidate: Equatable, Sendable {
    public enum Source: String, Sendable {
        case pinned
        case history
        case directPath
        case childDirectory
    }

    public let path: String
    public let title: String
    public let subtitle: String
    public let source: Source
    public let score: Int

    public init(path: String, title: String, subtitle: String, source: Source, score: Int) {
        self.path = path
        self.title = title
        self.subtitle = subtitle
        self.source = source
        self.score = score
    }
}

public struct VisitHistory: Codable, Equatable, Sendable {
    public static let maxEntries = 1000

    public private(set) var entries: [VisitEntry]

    public init(entries: [VisitEntry] = []) {
        self.entries = entries
    }

    public mutating func recordVisit(path: String, at now: Date = Date()) {
        let normalized = DirectoryHistory.normalize(path)
        if let index = entries.firstIndex(where: { $0.path == normalized }) {
            entries[index].count += 1
            entries[index].lastVisitedAt = now
        } else {
            entries.append(VisitEntry(path: normalized, count: 1, lastVisitedAt: now))
        }
        if entries.count > Self.maxEntries {
            prune(now: now)
        }
    }

    public mutating func clear() {
        entries.removeAll()
    }

    public mutating func prune(now: Date = Date()) {
        entries.sort { lhs, rhs in
            let ls = Self.frecencyScore(for: lhs, now: now)
            let rs = Self.frecencyScore(for: rhs, now: now)
            if ls != rs { return ls > rs }
            return lhs.lastVisitedAt > rhs.lastVisitedAt
        }
        if entries.count > Self.maxEntries {
            entries.removeSubrange(Self.maxEntries..<entries.count)
        }
    }

    public static func frecencyScore(for entry: VisitEntry, now: Date = Date()) -> Double {
        let age = max(0, now.timeIntervalSince(entry.lastVisitedAt))
        let recencyWeight: Double
        if age < 3_600 {
            recencyWeight = 4.0
        } else if age < 86_400 {
            recencyWeight = 2.5
        } else if age < 7 * 86_400 {
            recencyWeight = 1.6
        } else if age < 30 * 86_400 {
            recencyWeight = 1.0
        } else {
            recencyWeight = 0.5
        }
        let smoothDecay = 1.0 / (1.0 + age / (86_400.0 * 30.0))
        return Double(entry.count) * (recencyWeight + smoothDecay * 0.25)
    }

    public func frecencyScore(for entry: VisitEntry, now: Date = Date()) -> Double {
        Self.frecencyScore(for: entry, now: now)
    }

    public func topEntries(
        limit: Int = 10,
        excluding excludedPaths: [String] = [],
        now: Date = Date()
    ) -> [VisitEntry] {
        guard limit > 0 else { return [] }
        let excludedSet = Set(excludedPaths.map {
            URL(fileURLWithPath: DirectoryHistory.normalize($0)).standardizedFileURL.path
        })
        let filtered = excludedSet.isEmpty ? entries : entries.filter { entry in
            let std = URL(fileURLWithPath: DirectoryHistory.normalize(entry.path)).standardizedFileURL.path
            return !excludedSet.contains(std)
        }
        return filtered.sorted { lhs, rhs in
            let ls = frecencyScore(for: lhs, now: now)
            let rs = frecencyScore(for: rhs, now: now)
            if ls != rs { return ls > rs }
            if lhs.lastVisitedAt != rhs.lastVisitedAt {
                return lhs.lastVisitedAt > rhs.lastVisitedAt
            }
            return lhs.path < rhs.path
        }.prefix(limit).map { $0 }
    }

    public func search(
        query: String,
        pinnedFolders: [String],
        now: Date = Date(),
        limit: Int = 30
    ) -> [JumpCandidate] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<String>()
        var results: [JumpCandidate] = []

        func consider(path: String, source: JumpCandidate.Source, baseScore: Double) {
            let normalized = DirectoryHistory.normalize(path)
            guard !seen.contains(normalized) else { return }
            let totalScore: Int
            if trimmed.isEmpty {
                totalScore = Int((baseScore * 10).rounded())
            } else if let match = FuzzyMatcher.score(query: trimmed, candidate: normalized) {
                let weightBoost = min(Int((baseScore * 3).rounded()), 80)
                totalScore = match.score + weightBoost
            } else {
                return
            }
            seen.insert(normalized)
            results.append(JumpCandidate(
                path: normalized,
                title: DirectoryHistory.displayTitle(for: normalized),
                subtitle: compactParentPath(of: normalized),
                source: source,
                score: totalScore
            ))
        }

        for (idx, pinned) in pinnedFolders.enumerated() {
            consider(path: pinned, source: .pinned, baseScore: Double(120 - min(idx, 60)))
        }

        for entry in entries {
            let frecency = frecencyScore(for: entry, now: now)
            consider(path: entry.path, source: .history, baseScore: frecency)
        }

        return results.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.source != rhs.source { return lhs.source == .pinned }
            return lhs.path < rhs.path
        }.prefix(limit).map { $0 }
    }

    public static func compactPath(_ path: String) -> String {
        let normalized = DirectoryHistory.normalize(path)
        let home = DirectoryHistory.normalize(NSHomeDirectory())
        if normalized == home { return "~" }
        if normalized.hasPrefix(home + "/") {
            return "~" + String(normalized.dropFirst(home.count))
        }
        return normalized
    }

    private func compactParentPath(of path: String) -> String {
        guard let parent = DirectoryHistory.parentPath(of: path) else { return "/" }
        return Self.compactPath(parent)
    }
}
