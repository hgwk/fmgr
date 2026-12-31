import Foundation

public enum FmgrCLIError: Error, LocalizedError, Equatable, Sendable {
    case invalidArguments(String)
    case missingValue(String)
    case pathNotFound(String)
    case notADirectory(String)
    case noMatch(String)
    case workspaceNotFound(String)
    case cannotDeleteLastWorkspace
    case cannotCloseLastTab

    public var errorDescription: String? {
        switch self {
        case let .invalidArguments(msg): return msg
        case let .missingValue(flag): return "Missing value for \(flag)"
        case let .pathNotFound(path): return "Path not found: \(path)"
        case let .notADirectory(path): return "Not a directory: \(path)"
        case let .noMatch(query): return "No matching target for '\(query)'"
        case let .workspaceNotFound(query): return "No workspace matches '\(query)' (see fmgr ws list)"
        case .cannotDeleteLastWorkspace: return "Cannot delete the last remaining workspace"
        case .cannotCloseLastTab: return "Cannot close the last remaining tab"
        }
    }
}

public struct RemoteCommand: Codable, Equatable, Sendable {
    public static let notificationName = "com.hgwk.fmgr.command"

    public enum Action: String, Codable, Sendable {
        case open
        case addBookmark
        case removeBookmark
        case addWorkspaceBookmark
        case removeWorkspaceBookmark
        case reopen
        case switchWorkspace
        case newWorkspace
        case renameWorkspace
        case setWorkspaceBadge
        case deleteWorkspace
        case closeTab
        case pinTab
        case resetTab
        case activityPing
        case diff
        case selectPaths
    }

    public let action: Action
    public let path: String?
    public let secondaryPath: String?
    public let selectPath: String?
    /// Items of the folder `path` to select together (`selectPaths` action).
    public let selectPaths: [String]?
    public let newTab: Bool
    public let split: Bool
    public let workspaceQuery: String?
    public let name: String?
    public let badge: String?
    public let section: String?
    public let mark: String?
    public let color: String?
    public let clearColor: Bool?
    public let label: String?
    public let clearLabel: Bool?
    public let index: Int?
    public let summary: String?
    public let from: String?
    public let note: String?

    public init(
        action: Action,
        path: String? = nil,
        secondaryPath: String? = nil,
        selectPath: String? = nil,
        selectPaths: [String]? = nil,
        newTab: Bool = false,
        split: Bool = false,
        workspaceQuery: String? = nil,
        name: String? = nil,
        badge: String? = nil,
        section: String? = nil,
        mark: String? = nil,
        color: String? = nil,
        clearColor: Bool? = nil,
        label: String? = nil,
        clearLabel: Bool? = nil,
        index: Int? = nil,
        summary: String? = nil,
        from: String? = nil,
        note: String? = nil
    ) {
        self.action = action
        self.path = path
        self.secondaryPath = secondaryPath
        self.selectPath = selectPath
        self.selectPaths = selectPaths
        self.newTab = newTab
        self.split = split
        self.workspaceQuery = workspaceQuery
        self.name = name
        self.badge = badge
        self.section = section
        self.mark = mark
        self.color = color
        self.clearColor = clearColor
        self.label = label
        self.clearLabel = clearLabel
        self.index = index
        self.summary = summary
        self.from = from
        self.note = note
    }

    public var descriptionSummary: String {
        if let summary, !summary.isEmpty { return summary }
        let leaf = (selectPath ?? path).map(DirectoryHistory.displayTitle(for:))
        var base: String
        let secTag = section.flatMap { $0.isEmpty ? nil : " [\($0)]" } ?? ""
        let markTag = mark.flatMap { $0.isEmpty ? nil : " •\($0)" } ?? ""
        switch action {
        case .open: base = "open \(leaf ?? "")".trimmingCharacters(in: .whitespaces)
        case .addBookmark: base = "bm add \(leaf ?? "")\(secTag)\(markTag)".trimmingCharacters(in: .whitespaces)
        case .removeBookmark: base = "bm rm \(leaf ?? "")\(secTag)\(markTag)".trimmingCharacters(in: .whitespaces)
        case .addWorkspaceBookmark: base = "bm add \(leaf ?? "") → \(name ?? "")\(secTag)\(markTag)".trimmingCharacters(in: .whitespaces)
        case .removeWorkspaceBookmark: base = "bm rm \(leaf ?? "") → \(name ?? "")\(secTag)\(markTag)".trimmingCharacters(in: .whitespaces)
        case .reopen: base = "reopen"
        case .switchWorkspace: base = "ws switch \(workspaceQuery ?? "")".trimmingCharacters(in: .whitespaces)
        case .newWorkspace: base = "ws new \(name ?? "")".trimmingCharacters(in: .whitespaces)
        case .renameWorkspace: base = "ws rename \(name ?? "")".trimmingCharacters(in: .whitespaces)
        case .setWorkspaceBadge: base = "ws badge \(workspaceQuery ?? "")".trimmingCharacters(in: .whitespaces)
        case .deleteWorkspace: base = "ws rm \(workspaceQuery ?? "")".trimmingCharacters(in: .whitespaces)
        case .closeTab: base = index.map { "tab close \($0)" } ?? "tab close"
        case .pinTab: base = "tab pin"
        case .resetTab: base = "tab reset"
        case .activityPing: base = "query"
        case .diff:
            let right = secondaryPath.map(DirectoryHistory.displayTitle(for:)) ?? ""
            base = "diff \(leaf ?? "") ↔ \(right)".trimmingCharacters(in: .whitespaces)
        case .selectPaths:
            let paths = selectPaths ?? []
            base = paths.count == 1
                ? "select \(DirectoryHistory.displayTitle(for: paths[0]))"
                : "select \(paths.count) items in \(leaf ?? "")".trimmingCharacters(in: .whitespaces)
        }
        if let from = from?.trimmingCharacters(in: .whitespacesAndNewlines), !from.isEmpty {
            base += " · \(from)"
        }
        if let note = note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            base += " — \(note)"
        }
        return base
    }
}
