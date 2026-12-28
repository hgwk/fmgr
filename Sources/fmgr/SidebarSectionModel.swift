import AppKit
import FmgrCore

@MainActor
enum SidebarSectionModel {
    enum Row {
        case bookmarksHeader
        case sectionHeader(title: String)
        case bookmarksEmptyHint(section: String?)
        case bookmark(
            path: String,
            section: String?,
            indexInSection: Int,
            isCurrent: Bool,
            depth: Int,
            hasChildren: Bool,
            isCollapsed: Bool,
            markTag: String?,
            markColor: String?
        )
        case recentHeader
        case recent(path: String)
        case locationsHeader(isCollapsed: Bool)
        case location(title: String, path: String, symbol: String, isCurrent: Bool)
        case downloadsHeader(isCollapsed: Bool)
        case download(name: String, path: String, isDirectory: Bool)
    }

    struct DropDestination {
        let section: String?
        let indexInSection: Int
        let highlightRow: Int
        let highlightOperation: NSTableView.DropOperation
    }

    static func buildRows(
        session: SessionController,
        locations: [SystemLocation] = SystemLocations.discover(),
        downloads: [DownloadItem] = RecentDownloads.list()
    ) -> [Row] {
        let currentPath = session.activeTab().map { BookmarkTree.canonicalKey($0.currentPath) }
        let groups = session.activeWorkspace.groupedBookmarks()
        let autoNest = session.autoNestBookmarksEnabled
        let collapsed = Set((session.activeWorkspace.collapsedBookmarkPaths ?? []).map(BookmarkTree.canonicalKey))
        var built: [Row] = [.bookmarksHeader]

        for group in groups {
            if let title = group.title {
                built.append(.sectionHeader(title: title))
            }
            if group.paths.isEmpty {
                if group.title != nil || groups.count == 1 {
                    built.append(.bookmarksEmptyHint(section: group.title))
                }
            } else {
                let nodes = BookmarkTree.build(paths: group.paths, autoNest: autoNest, collapsed: collapsed)
                for node in nodes {
                    let isCurrent = BookmarkTree.canonicalKey(node.path) == currentPath
                    let mark = session.activeWorkspace.bookmarkMark(for: node.path)
                    let resolvedColor = mark.map { BookmarkMarkColor.resolved(tag: $0.tag, itemColor: $0.color, tagColors: session.snapshot.bookmarkMarkColors) }
                    built.append(.bookmark(
                        path: node.path,
                        section: group.title,
                        indexInSection: node.sectionIndex,
                        isCurrent: isCurrent,
                        depth: node.depth,
                        hasChildren: node.hasChildren,
                        isCollapsed: node.isCollapsed,
                        markTag: mark?.tag,
                        markColor: resolvedColor
                    ))
                }
            }
        }

        let recent = session.recentFolders(limit: 10, excludingPinned: true)
        if !recent.isEmpty {
            built.append(.recentHeader)
            for entry in recent {
                built.append(.recent(path: entry.path))
            }
        }
        if !locations.isEmpty {
            let collapsed = session.isLocationsCollapsed
            built.append(.locationsHeader(isCollapsed: collapsed))
            if !collapsed {
                for loc in locations {
                    let isCurrent = BookmarkTree.canonicalKey(loc.path) == currentPath
                    built.append(.location(title: loc.title, path: loc.path, symbol: loc.symbol, isCurrent: isCurrent))
                }
            }
        }
        if !downloads.isEmpty {
            let collapsed = session.isDownloadsCollapsed
            built.append(.downloadsHeader(isCollapsed: collapsed))
            if !collapsed {
                for item in downloads {
                    built.append(.download(name: item.name, path: item.path, isDirectory: item.isDirectory))
                }
            }
        }
        return built
    }

    static func bookmarkDropDestination(
        row: Int,
        dropOperation: NSTableView.DropOperation,
        in rows: [Row],
        groups: [BookmarkGroup],
        preferAboveLine: Bool
    ) -> DropDestination? {
        guard rows.indices.contains(row) else { return nil }
        let countFor = { (section: String?) -> Int in
            groups.first(where: { $0.title == section })?.paths.count ?? 0
        }
        switch rows[row] {
        case .bookmarksHeader:
            return DropDestination(section: nil, indexInSection: countFor(nil), highlightRow: row, highlightOperation: .on)
        case let .sectionHeader(title):
            if dropOperation == .above,
               let idx = groups.firstIndex(where: { $0.title == title }), idx > 0 {
                let prev = groups[idx - 1]
                return DropDestination(section: prev.title, indexInSection: prev.paths.count, highlightRow: row, highlightOperation: .above)
            }
            return DropDestination(section: title, indexInSection: countFor(title), highlightRow: row, highlightOperation: .on)
        case let .bookmarksEmptyHint(section):
            return DropDestination(section: section, indexInSection: 0, highlightRow: row, highlightOperation: .on)
        case let .bookmark(_, section, idx, _, _, _, _, _, _):
            let op: NSTableView.DropOperation = (preferAboveLine || dropOperation == .above) ? .above : .on
            return DropDestination(section: section, indexInSection: idx, highlightRow: row, highlightOperation: op)
        case .recentHeader:
            guard dropOperation == .above, let last = groups.last else { return nil }
            return DropDestination(section: last.title, indexInSection: last.paths.count, highlightRow: row, highlightOperation: .above)
        case .recent, .locationsHeader, .location, .downloadsHeader, .download:
            return nil
        }
    }
}
