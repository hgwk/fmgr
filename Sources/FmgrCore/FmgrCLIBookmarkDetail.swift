import Foundation

/// One row of `fmgr bm list --details`.
struct FmgrCLIBookmarkDetail: Encodable {
    let path: String
    let mark: String?
    /// The color shown in the sidebar: the item's own, the tag's, or the tag's default.
    let color: String?
    let label: String?
    let section: String?

    init(path: String, in workspace: WorkspaceState, tagColors: [String: String]?) {
        let itemMark = workspace.bookmarkMark(for: path)
        self.path = path
        mark = itemMark?.tag
        color = itemMark.map { BookmarkMarkColor.resolved(tag: $0.tag, itemColor: $0.color, tagColors: tagColors) }
        label = workspace.bookmarkLabel(for: path)
        section = workspace.bookmarkSectionByPath?[DirectoryHistory.normalize(path)]
    }

    /// Always five fields, empty when unset. Tabs and newlines inside a value become spaces.
    var tabSeparatedLine: String {
        [path, mark, color, label, section]
            .map { ($0 ?? "").components(separatedBy: CharacterSet(charactersIn: "\t\r\n")).joined(separator: " ") }
            .joined(separator: "\t")
    }
}
