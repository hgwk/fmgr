import Foundation

public enum SearchRecency: String, CaseIterable, Sendable {
    case anyTime
    case lastDay
    case last7Days
    case last30Days

    public var label: String {
        switch self {
        case .anyTime: return "Any time"
        case .lastDay: return "24h"
        case .last7Days: return "7 days"
        case .last30Days: return "30 days"
        }
    }

    public func cutoffDate(now: Date = Date()) -> Date? {
        switch self {
        case .anyTime: return nil
        case .lastDay: return now.addingTimeInterval(-86_400)
        case .last7Days: return now.addingTimeInterval(-7 * 86_400)
        case .last30Days: return now.addingTimeInterval(-30 * 86_400)
        }
    }
}

public struct SubtreeSearchOptions: Equatable, Sendable {
    public var query: String
    public var fileExtension: String
    public var recency: SearchRecency

    public init(query: String = "", fileExtension: String = "", recency: SearchRecency = .anyTime) {
        self.query = query
        self.fileExtension = fileExtension
        self.recency = recency
    }

    public var normalizedExtension: String {
        var ext = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        while ext.hasPrefix(".") {
            ext.removeFirst()
        }
        return ext.lowercased()
    }
}

public enum SubtreeSearchQuery {
    public static func buildPredicate(options: SubtreeSearchOptions, now: Date = Date()) -> NSPredicate? {
        var clauses: [NSPredicate] = []
        let trimmedQuery = options.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let tagText = FinderTags.searchText(in: trimmedQuery) {
            clauses.append(
                tagText.isEmpty
                    ? NSPredicate(format: "kMDItemUserTags LIKE '*'")
                    : NSPredicate(
                        format: "kMDItemUserTags CONTAINS[cd] %@",
                        argumentArray: [tagText.precomposedStringWithCanonicalMapping]
                    )
            )
        } else if !trimmedQuery.isEmpty {
            clauses.append(
                NSPredicate(
                    format: "kMDItemFSName CONTAINS[cd] %@",
                    argumentArray: [trimmedQuery.precomposedStringWithCanonicalMapping]
                )
            )
        }
        let ext = options.normalizedExtension
        if !ext.isEmpty {
            clauses.append(
                NSPredicate(
                    format: "kMDItemFSName ENDSWITH[cd] %@",
                    argumentArray: [".\(ext)"]
                )
            )
        }
        if let cutoff = options.recency.cutoffDate(now: now) {
            clauses.append(
                NSPredicate(
                    format: "kMDItemFSContentChangeDate >= %@",
                    argumentArray: [cutoff]
                )
            )
        }
        if clauses.isEmpty { return nil }
        if clauses.count == 1 { return clauses[0] }
        return NSCompoundPredicate(andPredicateWithSubpredicates: clauses)
    }

    public static func relativePath(of url: URL, under rootURL: URL) -> String {
        let itemPath = canonicalPath(url)
        let rootPath = canonicalPath(rootURL)
        let itemKey = systemSymlinkNormalized(itemPath)
        let rootKey = systemSymlinkNormalized(rootPath)
        if itemKey == rootKey { return "." }
        let prefix = rootKey == "/" ? "/" : rootKey + "/"
        if itemKey.hasPrefix(prefix) {
            return String(itemKey.dropFirst(prefix.count))
        }
        return itemPath
    }

    private static func canonicalPath(_ url: URL) -> String {
        var path = url.resolvingSymlinksInPath().standardizedFileURL.path.precomposedStringWithCanonicalMapping
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    private static func systemSymlinkNormalized(_ path: String) -> String {
        for base in ["/var", "/tmp", "/etc"] {
            let privateBase = "/private" + base
            if path == privateBase { return base }
            if path.hasPrefix(privateBase + "/") {
                return String(path.dropFirst("/private".count))
            }
        }
        return path
    }
}
