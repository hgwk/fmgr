import Foundation

public enum FileSortKey: String, Codable, Sendable, CaseIterable {
    case name
    case modifiedDate
    case size
    case kind
}

public enum ViewMode: String, Codable, Sendable, CaseIterable {
    case list
    case column
    case grid
}

public enum PaneSide: String, Codable, Sendable {
    case left
    case right

    public var other: PaneSide {
        self == .left ? .right : .left
    }
}

public struct FileEntry: Equatable, Hashable, Sendable {
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let isPackage: Bool
    public let isHidden: Bool
    public let isSymlink: Bool
    public let size: Int64?
    public let modifiedAt: Date?
    public let kind: String
    public let cloudStatus: CloudItemStatus
    /// Empty until `FinderTagLoader` fills it in; listing a folder does not read tags.
    public private(set) var tags: [FinderTag]

    public init(
        url: URL,
        name: String,
        isDirectory: Bool,
        isPackage: Bool = false,
        isHidden: Bool = false,
        isSymlink: Bool = false,
        size: Int64? = nil,
        modifiedAt: Date? = nil,
        kind: String = "Document",
        cloudStatus: CloudItemStatus = .local,
        tags: [FinderTag] = []
    ) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isHidden = isHidden
        self.isSymlink = isSymlink
        self.size = size
        self.modifiedAt = modifiedAt
        self.kind = kind
        self.cloudStatus = cloudStatus
        self.tags = tags
    }

    public var tagNames: [String] { tags.map(\.name) }

    public func withTags(_ tags: [FinderTag]) -> FileEntry {
        var copy = self
        copy.tags = tags
        return copy
    }

    public var isTraversableDirectory: Bool {
        isDirectory && !isPackage
    }

    public var path: String {
        url.path
    }

    public static func sort(
        _ entries: [FileEntry],
        key: FileSortKey,
        ascending: Bool
    ) -> [FileEntry] {
        entries.sorted { lhs, rhs in
            // Always group browsable folders before files and packages.
            if lhs.isTraversableDirectory != rhs.isTraversableDirectory {
                return lhs.isTraversableDirectory && !rhs.isTraversableDirectory
            }
            let comparison = compareValues(lhs, rhs, key: key)
            if comparison == .orderedSame {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
        }
    }

    /// Sort by Size also orders folders whose size was calculated; the others follow them by name in both directions.
    public static func sort(
        _ entries: [FileEntry],
        key: FileSortKey,
        ascending: Bool,
        folderSizes: [String: Int64]
    ) -> [FileEntry] {
        let sorted = sort(entries, key: key, ascending: ascending)
        guard key == .size, !folderSizes.isEmpty else { return sorted }
        // Folders come first and are already ordered by name, which breaks ties below.
        let folderCount = sorted.firstIndex { !$0.isTraversableDirectory } ?? sorted.count
        let folders = sorted[..<folderCount].enumerated().map { (index: $0.offset, entry: $0.element, bytes: folderSizes[$0.element.path]) }
        let ordered = folders.sorted { lhs, rhs in
            switch (lhs.bytes, rhs.bytes) {
            case let (l?, r?) where l != r: return ascending ? l < r : l > r
            case (_?, nil): return true
            case (nil, _?): return false
            default: return lhs.index < rhs.index
            }
        }
        return ordered.map(\.entry) + sorted[folderCount...]
    }

    private static func compareValues(
        _ lhs: FileEntry,
        _ rhs: FileEntry,
        key: FileSortKey
    ) -> ComparisonResult {
        switch key {
        case .name:
            return lhs.name.localizedStandardCompare(rhs.name)
        case .modifiedDate:
            switch (lhs.modifiedAt, rhs.modifiedAt) {
            case let (l?, r?): return l.compare(r)
            case (_?, nil): return .orderedAscending
            case (nil, _?): return .orderedDescending
            case (nil, nil): return .orderedSame
            }
        case .size:
            switch (lhs.size, rhs.size) {
            case let (l?, r?):
                if l == r { return .orderedSame }
                return l < r ? .orderedAscending : .orderedDescending
            case (_?, nil): return .orderedAscending
            case (nil, _?): return .orderedDescending
            case (nil, nil): return .orderedSame
            }
        case .kind:
            return lhs.kind.localizedStandardCompare(rhs.kind)
        }
    }
}
