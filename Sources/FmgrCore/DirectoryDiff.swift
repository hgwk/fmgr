import CryptoKit
import Foundation

public enum DiffBadge: String, Codable, Equatable, Sendable {
    case identical
    case newerHere
    case olderHere
    case different
    case onlyHere

    public var symbol: String {
        switch self {
        case .identical: return "="
        case .newerHere: return "↑"
        case .olderHere: return "↓"
        case .different: return "≠"
        case .onlyHere: return "+"
        }
    }

    public var tooltip: String {
        switch self {
        case .identical: return "Identical in both panes"
        case .newerHere: return "Newer in this pane"
        case .olderHere: return "Older in this pane"
        case .different: return "Content differs"
        case .onlyHere: return "Only in this pane"
        }
    }
}

public struct DiffSummary: Codable, Equatable, Sendable {
    public let leftOnly: [String]
    public let rightOnly: [String]
    public let leftNewer: [String]
    public let rightNewer: [String]
    public let different: [String]
    public let identical: [String]

    public init(
        leftOnly: [String],
        rightOnly: [String],
        leftNewer: [String],
        rightNewer: [String],
        different: [String],
        identical: [String]
    ) {
        self.leftOnly = leftOnly
        self.rightOnly = rightOnly
        self.leftNewer = leftNewer
        self.rightNewer = rightNewer
        self.different = different
        self.identical = identical
    }

    public var identicalCount: Int { identical.count }
    public var leftOnlyCount: Int { leftOnly.count }
    public var rightOnlyCount: Int { rightOnly.count }
    public var differingCount: Int { leftNewer.count + rightNewer.count + different.count }

    public var compactText: String {
        "=\(identicalCount)  ↑\(leftNewer.count)  ↓\(rightNewer.count)  ≠\(different.count)  +\(leftOnlyCount)/\(rightOnlyCount)"
    }
}

public enum DirectoryDiff {
    private static let hashChunkSize = 64 * 1024
    private static let timeEpsilon: TimeInterval = 1.0

    public static func canonicalKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    public static func compare(
        left: [FileEntry],
        right: [FileEntry],
        hashFiles: Bool = true,
        maxFilesToHash: Int = 200,
        maxHashBytes: Int64 = 32 * 1024 * 1024
    ) -> (leftBadges: [String: DiffBadge], rightBadges: [String: DiffBadge], summary: DiffSummary) {
        var leftMap: [String: FileEntry] = [:]
        for entry in left { leftMap[canonicalKey(entry.name)] = entry }
        var rightMap: [String: FileEntry] = [:]
        for entry in right { rightMap[canonicalKey(entry.name)] = entry }

        var leftBadges: [String: DiffBadge] = [:]
        var rightBadges: [String: DiffBadge] = [:]
        var leftOnly: [String] = []
        var rightOnly: [String] = []
        var leftNewer: [String] = []
        var rightNewer: [String] = []
        var different: [String] = []
        var identical: [String] = []
        var hashedCount = 0

        let keys = Set(leftMap.keys).union(rightMap.keys).sorted()
        for key in keys {
            switch (leftMap[key], rightMap[key]) {
            case let (l?, nil):
                leftBadges[key] = .onlyHere
                leftOnly.append(l.name)
            case let (nil, r?):
                rightBadges[key] = .onlyHere
                rightOnly.append(r.name)
            case let (l?, r?):
                if l.isTraversableDirectory && r.isTraversableDirectory {
                    leftBadges[key] = .identical
                    rightBadges[key] = .identical
                    identical.append(l.name)
                } else if l.isTraversableDirectory != r.isTraversableDirectory {
                    leftBadges[key] = .different
                    rightBadges[key] = .different
                    different.append(l.name)
                } else {
                    let result = compareFiles(
                        left: l,
                        right: r,
                        hashFiles: hashFiles,
                        hashedCount: &hashedCount,
                        maxFilesToHash: maxFilesToHash,
                        maxHashBytes: maxHashBytes
                    )
                    leftBadges[key] = result.0
                    rightBadges[key] = result.1
                    switch result.0 {
                    case .identical: identical.append(l.name)
                    case .newerHere: leftNewer.append(l.name)
                    case .olderHere: rightNewer.append(l.name)
                    default: different.append(l.name)
                    }
                }
            case (nil, nil):
                break
            }
        }

        let summary = DiffSummary(
            leftOnly: leftOnly.sorted(),
            rightOnly: rightOnly.sorted(),
            leftNewer: leftNewer.sorted(),
            rightNewer: rightNewer.sorted(),
            different: different.sorted(),
            identical: identical.sorted()
        )
        return (leftBadges, rightBadges, summary)
    }

    private static func compareFiles(
        left: FileEntry,
        right: FileEntry,
        hashFiles: Bool,
        hashedCount: inout Int,
        maxFilesToHash: Int,
        maxHashBytes: Int64
    ) -> (DiffBadge, DiffBadge) {
        if let lSize = left.size, let rSize = right.size, lSize != rSize {
            return compareByModifiedDate(left: left.modifiedAt, right: right.modifiedAt, fallbackDifferent: true)
        }

        let sizeForCheck = max(left.size ?? 0, right.size ?? 0)
        if hashFiles, hashedCount < maxFilesToHash, sizeForCheck <= maxHashBytes,
           left.cloudStatus != .cloudOnly, right.cloudStatus != .cloudOnly {
            let lResolved = left.url.resolvingSymlinksInPath()
            let rResolved = right.url.resolvingSymlinksInPath()
            if !CloudItemStatus.isDataless(path: lResolved.path),
               !CloudItemStatus.isDataless(path: rResolved.path) {
                hashedCount += 1
                if let lHash = sha256(for: lResolved), let rHash = sha256(for: rResolved) {
                    if lHash == rHash {
                        return (.identical, .identical)
                    }
                    return compareByModifiedDate(left: left.modifiedAt, right: right.modifiedAt, fallbackDifferent: true)
                }
            }
        }

        return compareByModifiedDate(left: left.modifiedAt, right: right.modifiedAt, fallbackDifferent: false)
    }

    private static func compareByModifiedDate(
        left: Date?,
        right: Date?,
        fallbackDifferent: Bool
    ) -> (DiffBadge, DiffBadge) {
        if let lDate = left, let rDate = right {
            let delta = lDate.timeIntervalSince(rDate)
            if delta > timeEpsilon { return (.newerHere, .olderHere) }
            if delta < -timeEpsilon { return (.olderHere, .newerHere) }
        }
        return fallbackDifferent ? (.different, .different) : (.identical, .identical)
    }

    private static func sha256(for url: URL) -> SHA256.Digest? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            guard let chunk = try? handle.read(upToCount: hashChunkSize), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize()
    }
}
