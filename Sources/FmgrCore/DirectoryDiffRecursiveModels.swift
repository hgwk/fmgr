import Foundation

public struct RecursiveDiffOptions: Equatable, Sendable {
    public static let defaultIgnoredNames: Set<String> = [
        ".git", "node_modules", ".build", "DerivedData", ".DS_Store",
    ]

    public var ignoredNames: Set<String>
    public var hashFiles: Bool
    public var maxEntries: Int
    public var maxFilesToHash: Int
    public var maxHashBytes: Int64
    public var timeoutSeconds: TimeInterval

    public init(
        ignoredNames: Set<String> = RecursiveDiffOptions.defaultIgnoredNames,
        hashFiles: Bool = true,
        maxEntries: Int = 10_000,
        maxFilesToHash: Int = 200,
        maxHashBytes: Int64 = 32 * 1024 * 1024,
        timeoutSeconds: TimeInterval = 3.0
    ) {
        self.ignoredNames = ignoredNames
        self.hashFiles = hashFiles
        self.maxEntries = max(1, maxEntries)
        self.maxFilesToHash = max(0, maxFilesToHash)
        self.maxHashBytes = max(0, maxHashBytes)
        self.timeoutSeconds = max(0.05, timeoutSeconds)
    }
}

public struct RecursiveDiffSummary: Codable, Equatable, Sendable {
    public let leftOnly: [String]
    public let rightOnly: [String]
    public let leftNewer: [String]
    public let rightNewer: [String]
    public let different: [String]
    public let identical: [String]
    public let truncated: Bool
    public let truncationReason: String?
    public let skippedCloudCount: Int

    public init(
        leftOnly: [String],
        rightOnly: [String],
        leftNewer: [String],
        rightNewer: [String],
        different: [String],
        identical: [String],
        truncated: Bool = false,
        truncationReason: String? = nil,
        skippedCloudCount: Int = 0
    ) {
        self.leftOnly = leftOnly
        self.rightOnly = rightOnly
        self.leftNewer = leftNewer
        self.rightNewer = rightNewer
        self.different = different
        self.identical = identical
        self.truncated = truncated
        self.truncationReason = truncationReason
        self.skippedCloudCount = skippedCloudCount
    }

    public var identicalCount: Int { identical.count }
    public var leftOnlyCount: Int { leftOnly.count }
    public var rightOnlyCount: Int { rightOnly.count }
    public var differingCount: Int { leftNewer.count + rightNewer.count + different.count }

    public var compactText: String {
        var text = "=\(identicalCount)  ↑\(leftNewer.count)  ↓\(rightNewer.count)  ≠\(different.count)  +\(leftOnlyCount)/\(rightOnlyCount)"
        if skippedCloudCount > 0 { text += "  [\(skippedCloudCount) cloud]" }
        if truncated { text += "  [truncated]" }
        return text
    }
}

public struct RecursiveDiffResult: Equatable, Sendable {
    public let summary: RecursiveDiffSummary
    public let leftTopLevelBadges: [String: DiffBadge]
    public let rightTopLevelBadges: [String: DiffBadge]

    public init(
        summary: RecursiveDiffSummary,
        leftTopLevelBadges: [String: DiffBadge],
        rightTopLevelBadges: [String: DiffBadge]
    ) {
        self.summary = summary
        self.leftTopLevelBadges = leftTopLevelBadges
        self.rightTopLevelBadges = rightTopLevelBadges
    }
}
