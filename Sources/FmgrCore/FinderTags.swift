import Darwin
import Foundation

/// The seven Finder tag colors, in Finder's menu order. Raw values are the color numbers Finder stores on disk.
public enum FinderTagColor: Int, CaseIterable, Sendable {
    case red = 6
    case orange = 7
    case yellow = 5
    case green = 2
    case blue = 4
    case purple = 3
    case gray = 1

    /// The default English tag name, written when fmgr adds this color.
    public var name: String {
        switch self {
        case .red: return "Red"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .blue: return "Blue"
        case .purple: return "Purple"
        case .gray: return "Gray"
        }
    }

    /// The default name in a Korean Finder, treated as the same tag as `name`.
    private var koreanName: String {
        switch self {
        case .red: return "빨간색"
        case .orange: return "주황색"
        case .yellow: return "노란색"
        case .green: return "초록색"
        case .blue: return "파란색"
        case .purple: return "보라색"
        case .gray: return "회색"
        }
    }

    init?(defaultName: String) {
        guard let match = Self.allCases.first(where: {
            $0.name.caseInsensitiveCompare(defaultName) == .orderedSame || $0.koreanName == defaultName
        }) else { return nil }
        self = match
    }
}

public struct FinderTag: Hashable, Sendable {
    public let name: String
    /// `nil` for a custom tag without a color.
    public let color: FinderTagColor?

    public init(name: String, color: FinderTagColor? = nil) {
        self.name = name
        self.color = color ?? FinderTagColor(defaultName: name)
    }

    public init(_ color: FinderTagColor) {
        self.init(name: color.name, color: color)
    }

    /// Set only for Finder's own color tags; `nil` for custom tags, even colored ones.
    public var standardColor: FinderTagColor? { FinderTagColor(defaultName: name) }

    /// On disk a tag is `name`, or `name`, a line feed, and the color number.
    init?(stored: String) {
        let parts = stored.split(separator: "\n", maxSplits: 1)
        guard let name = parts.first, !name.isEmpty else { return nil }
        let number = parts.count > 1 ? Int(parts[1]) : nil
        self.init(name: String(name), color: number.flatMap(FinderTagColor.init(rawValue:)))
    }

    var stored: String { "\(name)\n\(color?.rawValue ?? 0)" }
}

public enum FinderTagState: Sendable {
    case off
    case mixed
    case on
}

/// Reads and writes Finder tags.
/// `URLResourceKey.tagNamesKey` is not used: writing it resets the color of every custom tag on the item.
public enum FinderTags {
    static let attributeName = "com.apple.metadata:_kMDItemUserTags"
    private static let finderInfoName = "com.apple.FinderInfo"

    /// A link is read and changed itself, never its target.
    public static func read(path: String) -> [FinderTag] {
        let size = getxattr(path, attributeName, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return [] }
        var data = Data(count: size)
        let count = data.withUnsafeMutableBytes { getxattr(path, attributeName, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        guard count > 0,
              let list = try? PropertyListSerialization.propertyList(from: data.prefix(count), format: nil) as? [String]
        else { return [] }
        return list.compactMap(FinderTag.init(stored:))
    }

    /// An empty list removes the attribute.
    public static func write(_ tags: [FinderTag], path: String) throws {
        if tags.isEmpty {
            if removexattr(path, attributeName, XATTR_NOFOLLOW) != 0, errno != ENOATTR { throw currentError() }
        } else {
            let data = try PropertyListSerialization.data(fromPropertyList: tags.map(\.stored), format: .binary, options: 0)
            let status = data.withUnsafeBytes { setxattr(path, attributeName, $0.baseAddress, data.count, 0, XATTR_NOFOLLOW) }
            if status != 0 { throw currentError() }
        }
        updateLegacyLabel(tags.last { $0.color != nil }?.color, path: path)
    }

    private static func currentError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    /// Finder mirrors the last colored tag in three label bits of `FinderInfo`. The tags are already saved, so a failure is ignored.
    private static func updateLegacyLabel(_ color: FinderTagColor?, path: String) {
        var info = [UInt8](repeating: 0, count: 32)
        let hasInfo = getxattr(path, finderInfoName, &info, info.count, 0, XATTR_NOFOLLOW) > 0
        let flags = (info[9] & ~0x0E) | UInt8((color?.rawValue ?? 0) << 1)
        guard flags != info[9] else { return }
        info[9] = flags
        if info.contains(where: { $0 != 0 }) {
            _ = setxattr(path, finderInfoName, info, info.count, 0, XATTR_NOFOLLOW)
        } else if hasInfo {
            _ = removexattr(path, finderInfoName, XATTR_NOFOLLOW)
        }
    }

    public static func state(of color: FinderTagColor, in tagLists: [[FinderTag]]) -> FinderTagState {
        let count = tagLists.count { list in list.contains { $0.standardColor == color } }
        if count == 0 { return .off }
        return count == tagLists.count ? .on : .mixed
    }

    /// Adds or removes one color tag and leaves every other tag, and its order, alone.
    public static func setting(_ color: FinderTagColor, on isOn: Bool, in tags: [FinderTag]) -> [FinderTag] {
        guard isOn else { return tags.filter { $0.standardColor != color } }
        return tags.contains { $0.standardColor == color } ? tags : tags + [FinderTag(color)]
    }

    /// Dots to draw: the last three colors, or one `nil` (hollow) when the item has only colorless tags.
    public static func dots(for tags: [FinderTag]) -> [FinderTagColor?] {
        let colors = tags.compactMap(\.color)
        if colors.isEmpty { return tags.isEmpty ? [] : [nil] }
        return colors.suffix(3).map { $0 }
    }

    /// The text after a leading `tag:`, or `nil` when `query` is an ordinary search. Empty means "any tag".
    static func searchText(in query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let prefix = trimmed.range(of: "tag:", options: [.anchored, .caseInsensitive]) else { return nil }
        return trimmed[prefix.upperBound...].trimmingCharacters(in: .whitespaces)
    }

    static func matches(_ tags: [FinderTag], searchText: String) -> Bool {
        guard !searchText.isEmpty else { return !tags.isEmpty }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return tags.contains { tag in
            tag.name.range(of: searchText, options: options) != nil
                || tag.standardColor?.name.range(of: searchText, options: options) != nil
        }
    }
}
