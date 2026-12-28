import AppKit
import FmgrCore

@MainActor
final class SidebarViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    static let bookmarkDragType = NSPasteboard.PasteboardType("com.hgwk.fmgr.bookmark-path")
    typealias Row = SidebarSectionModel.Row

    let session: SessionController
    private let scrollView = NSScrollView()
    private let tableView = SidebarTableView()
    private var cachedLocations: [SystemLocation] = []
    private var lastLocationsRefresh: Date?
    private var cachedDownloads: [DownloadItem] = []
    private var lastDownloadsRefresh: Date?
    var rows: [Row] = []

    var onOpenFolder: ((String) -> Void)?
    var onOpenFolderNewTab: ((String) -> Void)?
    var onOpenFolderOtherPane: ((String) -> Void)?
    var onOpenFile: ((String, Bool) -> Void)?
    var onQuickLook: (([URL]) -> Void)?
    var onDropFilesToFolder: (([URL], URL, DropAction) -> Void)?
    var onBookmarksAdded: ((Int) -> Void)?
    var onCreateBookmarkSection: (() -> Void)?
    var onRenameBookmarkSection: ((String) -> Void)?
    var onDeleteBookmarkSection: ((String) -> Void)?

    init(session: SessionController) {
        self.session = session
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func loadView() {
        let floating = FloatingPanelView(edge: .left)
        let card = floating.contentContainer

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.backgroundColor = .clear
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("sidebar"))
        column.minWidth = 80
        column.width = 180
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.autoresizingMask = [.width]
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.rowHeight = 30
        tableView.floatsGroupRows = false
        tableView.delegate = self
        tableView.dataSource = self
        tableView.registerForDraggedTypes([Self.bookmarkDragType, .fileURL])
        tableView.draggingDestinationFeedbackStyle = .gap
        tableView.menuProvider = { [weak self] row in self?.menuForRow(row) }
        tableView.onMiddleClickRow = { [weak self] row in self?.handleMiddleClick(row) }
        tableView.target = self
        tableView.action = #selector(rowClicked)

        scrollView.documentView = tableView
        card.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            scrollView.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
        ])
        view = floating
        tableView.sizeLastColumnToFit()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        tableView.sizeLastColumnToFit()
    }

    func reload() {
        let now = Date()
        if lastLocationsRefresh.map({ now.timeIntervalSince($0) > 5 }) ?? true {
            cachedLocations = SystemLocations.discover()
            lastLocationsRefresh = now
        }
        if lastDownloadsRefresh.map({ now.timeIntervalSince($0) > 5 }) ?? true {
            cachedDownloads = RecentDownloads.list(limit: 5)
            lastDownloadsRefresh = now
        }
        rows = SidebarSectionModel.buildRows(session: session, locations: cachedLocations, downloads: cachedDownloads)
        tableView.reloadData()
        tableView.sizeLastColumnToFit()
        if let activeRow = rows.firstIndex(where: {
            if case let .bookmark(_, _, _, isCurrent, _, _, _, _, _) = $0 { return isCurrent }
            return false
        }) ?? rows.firstIndex(where: {
            if case let .location(_, _, _, isCurrent) = $0 { return isCurrent }
            return false
        }) {
            tableView.selectRowIndexes(IndexSet(integer: activeRow), byExtendingSelection: false)
        } else {
            tableView.deselectAll(nil)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SidebarRowView()
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        switch rows[row] {
        case .bookmark, .recent, .location, .download: return true
        case .bookmarksHeader, .sectionHeader, .bookmarksEmptyHint, .recentHeader, .locationsHeader, .downloadsHeader: return false
        }
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[row] {
        case .bookmarksHeader, .recentHeader, .locationsHeader, .downloadsHeader: return 26
        case .sectionHeader: return 28
        case .bookmarksEmptyHint: return 28
        default: return 30
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .bookmarksHeader:
            return SidebarActionRowView(
                title: "BOOKMARKS", symbol: "star", tooltip: "Workspace Bookmarks (⌘D)",
                isHeader: true, addTooltip: "New Bookmark Section…",
                onAdd: { [weak self] in self?.onCreateBookmarkSection?() }
            )
        case let .sectionHeader(title):
            return SidebarSectionHeaderView(title: title)
        case let .bookmarksEmptyHint(section):
            let text = "Drop folders here"
            return SidebarActionRowView(
                title: text,
                symbol: "plus.circle.dashed",
                tooltip: section == nil ? "Drop folders here to bookmark" : "Drop folders here to add to \(section!)",
                symbolTint: FmgrTheme.secondaryInk
            )
        case let .bookmark(path, _, _, isCurrent, depth, hasChildren, isCollapsed, markTag, markColor):
            let alias = session.activeWorkspace.bookmarkLabel(for: path)
            let displayTitle = alias ?? DirectoryHistory.displayTitle(for: path)
            let baseTip = alias.map { "\($0) — \(path)" } ?? path
            return SidebarActionRowView(
                title: displayTitle,
                symbol: isCurrent ? "star.fill" : "folder",
                tooltip: markTag.map { "\(baseTip) (\($0))" } ?? baseTip,
                isCurrent: isCurrent,
                depth: depth,
                hasChildren: hasChildren,
                isCollapsed: isCollapsed,
                markTag: markTag,
                markColor: markColor,
                onToggleCollapse: hasChildren ? { [weak self] in self?.session.toggleBookmarkCollapsed(path) } : nil
            )
        case .recentHeader:
            return SidebarActionRowView(title: "RECENT", symbol: "clock", tooltip: "Recent Folders", isHeader: true)
        case let .recent(path):
            return SidebarActionRowView(title: DirectoryHistory.displayTitle(for: path), symbol: "clock", tooltip: path)
        case let .locationsHeader(isCollapsed):
            return SidebarActionRowView(
                title: "LOCATIONS",
                symbol: "internaldrive",
                tooltip: "Cloud Drives and Volumes",
                isHeader: true,
                isCollapsed: isCollapsed,
                onToggleCollapse: { [weak self] in self?.session.toggleLocationsCollapsed() }
            )
        case let .location(title, path, symbol, isCurrent):
            return SidebarActionRowView(title: title, symbol: symbol, tooltip: path, isCurrent: isCurrent)
        case let .downloadsHeader(isCollapsed):
            return SidebarActionRowView(
                title: "DOWNLOADS",
                symbol: "arrow.down.circle",
                tooltip: "Recent Downloads",
                isHeader: true,
                isCollapsed: isCollapsed,
                onToggleCollapse: { [weak self] in self?.session.toggleDownloadsCollapsed() }
            )
        case let .download(name, path, isDirectory):
            return SidebarActionRowView(title: name, symbol: isDirectory ? "folder" : "doc", tooltip: path)
        }
    }

    @objc private func rowClicked() {
        let row = tableView.clickedRow
        guard rows.indices.contains(row) else { return }
        let openInNewTab = NSApp.currentEvent?.modifierFlags.contains(.command) == true
        switch rows[row] {
        case let .bookmark(path, _, _, _, _, _, _, _, _), let .recent(path), let .location(_, path, _, _):
            if openInNewTab { onOpenFolderNewTab?(path) } else { onOpenFolder?(path) }
        case let .download(_, path, isDirectory):
            if isDirectory {
                if openInNewTab { onOpenFolderNewTab?(path) } else { onOpenFolder?(path) }
            } else {
                onOpenFile?(path, openInNewTab)
            }
        case .locationsHeader:
            session.toggleLocationsCollapsed()
        case .downloadsHeader:
            session.toggleDownloadsCollapsed()
        case .bookmarksHeader, .sectionHeader, .bookmarksEmptyHint, .recentHeader: break
        }
    }

    private func handleMiddleClick(_ row: Int) {
        guard rows.indices.contains(row) else { return }
        switch rows[row] {
        case let .bookmark(path, _, _, _, _, _, _, _, _), let .recent(path), let .location(_, path, _, _): onOpenFolderNewTab?(path)
        case let .download(_, path, isDirectory):
            if isDirectory { onOpenFolderNewTab?(path) } else { onOpenFile?(path, true) }
        default: break
        }
    }
}

@MainActor
private final class SidebarTableView: NSTableView {
    var menuProvider: ((Int) -> NSMenu?)?
    var onMiddleClickRow: ((Int) -> Void)?

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?(row(at: convert(event.locationInWindow, from: nil)))
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 {
            onMiddleClickRow?(row(at: convert(event.locationInWindow, from: nil)))
        } else {
            super.otherMouseDown(with: event)
        }
    }
}
