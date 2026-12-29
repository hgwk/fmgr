import Foundation

public struct DirectoryHistory: Codable, Equatable, Sendable {
    public static let maxEntries = 100

    public private(set) var entries: [String]
    public private(set) var index: Int

    public init(initialPath: String) {
        let normalized = Self.normalize(initialPath)
        self.entries = [normalized]
        self.index = 0
    }

    /// Repairs corrupt or oversized saved sessions so `currentPath` can never index out of bounds.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decoded = try container.decode([String].self, forKey: .entries)
        self.entries = decoded.isEmpty ? [Self.normalize(NSHomeDirectory())] : decoded
        self.index = min(max(0, try container.decode(Int.self, forKey: .index)), entries.count - 1)
        trimToMaxEntries()
    }

    /// Drops the oldest entries first, then the furthest forward ones, always keeping the current entry.
    private mutating func trimToMaxEntries() {
        let overflow = entries.count - Self.maxEntries
        guard overflow > 0 else { return }
        let dropped = min(overflow, index)
        entries.removeFirst(dropped)
        index -= dropped
        entries.removeLast(overflow - dropped)
    }

    private enum CodingKeys: String, CodingKey {
        case entries
        case index
    }

    public var currentPath: String {
        entries[index]
    }

    public var canGoBack: Bool {
        index > 0
    }

    public var canGoForward: Bool {
        index < entries.count - 1
    }

    public mutating func visit(_ path: String) {
        let normalized = Self.normalize(path)
        if entries[index] == normalized {
            return
        }
        if index < entries.count - 1 {
            entries.removeSubrange((index + 1)..<entries.count)
        }
        entries.append(normalized)
        index = entries.count - 1
        trimToMaxEntries()
    }

    @discardableResult
    public mutating func goBack() -> String? {
        guard canGoBack else { return nil }
        index -= 1
        return currentPath
    }

    @discardableResult
    public mutating func goForward() -> String? {
        guard canGoForward else { return nil }
        index += 1
        return currentPath
    }

    public var backEntries: [(index: Int, path: String)] {
        guard index > 0 else { return [] }
        return (0..<index).reversed().map { ($0, entries[$0]) }
    }

    public var forwardEntries: [(index: Int, path: String)] {
        guard index < entries.count - 1 else { return [] }
        return ((index + 1)..<entries.count).map { ($0, entries[$0]) }
    }

    @discardableResult
    public mutating func jump(to targetIndex: Int) -> String? {
        guard entries.indices.contains(targetIndex) else { return nil }
        index = targetIndex
        return currentPath
    }

    public static func normalize(_ rawPath: String) -> String {
        let expanded = (rawPath as NSString).expandingTildeInPath
        guard !expanded.isEmpty else { return "/" }
        var standardized = URL(fileURLWithPath: expanded).standardized.path
        while standardized.count > 1 && standardized.hasSuffix("/") {
            standardized.removeLast()
        }
        return standardized.isEmpty ? "/" : standardized
    }

    public static func parentPath(of path: String) -> String? {
        let normalized = normalize(path)
        guard normalized != "/" else { return nil }
        let parent = URL(fileURLWithPath: normalized).deletingLastPathComponent().path
        return normalize(parent)
    }

    public static func displayTitle(for path: String) -> String {
        let normalized = normalize(path)
        if normalized == "/" { return "/" }
        return URL(fileURLWithPath: normalized).lastPathComponent
    }
}
