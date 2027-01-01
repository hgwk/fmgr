import AppKit
import FmgrCore

@MainActor
final class ColumnViewController: NSViewController {
    private let scrollView = HorizontalWheelScrollView()
    let columnsStack = NSStackView()
    var columns: [DirectoryColumnView] = []
    var previewView: ColumnPreviewView?
    var previewDivider: NSView?
    var currentPath: String = NSHomeDirectory()
    var selectedFile: FileEntry?
    private(set) var activeColumnAllEntries: [FileEntry] = []
    private var recentChangeKeys: Set<String> = []
    private var bookmarkStates: [String: BookmarkBadgeState] = [:]
    var activeFilterQuery = ""
    var foldSidecars = false
    var foldOlderVersions = false
    var expandedVersionKeys: Set<VersionKey> = []
    var activeDiffBadges: [String: DiffBadge] = [:]
    var hideIdenticalInCompare = false
    var activeFoldedVersionCount = 0
    private var loadGeneration = 0
    private var loadTask: Task<Void, Never>?
    private var renderedFolders: [LoadedFolder] = []
    var activeColumnTotal = 0
    /// Set only while the columns are rebuilt, so an unchanged file keeps its preview without flicker.
    var reusablePreview: ColumnPreviewView?
    private var sortKey: FileSortKey = .name
    private var sortAscending = true
    private var showHidden = false
    var selectionContext: SelectionContext?
    private var pendingContext: SelectionContext?
    private var requestedSelectionProvider: (@MainActor () -> (target: String?, remembered: [String]))?

    var showInlinePreview = true {
        didSet {
            guard showInlinePreview != oldValue else { return }
            if showInlinePreview, let file = selectedFile {
                attachPreview(for: file)
            } else {
                removePreview()
            }
        }
    }

    var onActivatePane: (() -> Void)?
    var onNavigate: ((String) -> Void)?
    var onSelectionChange: (([FileEntry]) -> Void)?
    var onOpenEntries: (([FileEntry]) -> Void)?
    var onQuickLook: ((FileEntry) -> Void)?
    var onReveal: ((FileEntry) -> Void)?
    var onActiveColumnLoaded: ((Int, Int, String?) -> Void)?
    var onDropFiles: (([URL], URL, DropAction) -> Void)?
    var onToggleVersionStack: ((FileEntry) -> Void)?
    var onEscape: (() -> Bool)?
    var contextMenuProvider: (([FileEntry]) -> NSMenu)?
    var activeColumnCount = 0

    override func loadView() {
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.backgroundColor = .clear
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero

        columnsStack.orientation = .horizontal
        columnsStack.spacing = 0
        columnsStack.alignment = .top
        columnsStack.translatesAutoresizingMaskIntoConstraints = false

        let doc = ColumnDocView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(columnsStack)
        scrollView.documentView = doc

        NSLayoutConstraint.activate([
            columnsStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            columnsStack.topAnchor.constraint(equalTo: doc.topAnchor),
            columnsStack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            columnsStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            doc.heightAnchor.constraint(equalTo: scrollView.contentView.heightAnchor),
        ])
        view = scrollView
    }

    func focus() {
        guard let target = columns.last else { return }
        target.focus()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        updateTrailingColumnWidth()
    }

    func updateTrailingColumnWidth() {
        columns.last?.setPreferredWidth(DirectoryColumnView.minWidth)
    }

    func moveSelection(delta: Int) { columns.last?.moveSelection(delta: delta) }
    func openSelected() { columns.last?.openSelected() }
    func clearFilterState() { activeFilterQuery = "" }
    func setRecentChangeKeys(_ keys: Set<String>) { recentChangeKeys = keys; columns.last?.setRecentChangeKeys(keys) }
    func setBookmarkStates(_ states: [String: BookmarkBadgeState]) {
        guard bookmarkStates != states else { return }
        bookmarkStates = states
        columns.forEach { $0.setBookmarkStates(states) }
    }
    func selectAndReveal(path: String) -> Bool { columns.last?.selectAndReveal(path: path) ?? false }

    /// Replaces the active column's selection without scrolling.
    func restoreActiveSelection(_ paths: [String]) {
        guard let activeColumn = columns.last else { return }
        activeColumn.selectPaths(paths, reveal: false)
        syncPreviewWithActiveSelection()
    }

    private func syncPreviewWithActiveSelection() {
        let selected = activeColumnSelectedEntries()
        selectedFile = selected.count == 1 && !selected[0].isTraversableDirectory ? selected[0] : nil
        if let selectedFile, showInlinePreview { attachPreview(for: selectedFile) } else { removePreview() }
    }

    /// `requestedSelection` is read after loading so a selection made meanwhile is not overwritten.
    /// `skipsUnchanged` leaves the columns alone when they already show what was loaded.
    func reload(
        context: SelectionContext,
        showHidden: Bool,
        skipsUnchanged: Bool,
        requestedSelection: @escaping @MainActor () -> (target: String?, remembered: [String])
    ) -> Task<Void, Never> {
        self.currentPath = context.folder
        self.sortKey = context.sortKey
        self.sortAscending = context.sortAscending
        self.pendingContext = context
        self.requestedSelectionProvider = requestedSelection
        self.showHidden = showHidden
        loadGeneration += 1
        let generation = loadGeneration

        let chain = ancestorChain(for: currentPath)
        let knownTags = FinderTagLoader.knownTags(in: columns.flatMap(\.entries) + activeColumnAllEntries)
        loadTask?.cancel()
        let task = Task.detached(priority: .userInitiated) { [sortKey, sortAscending, showHidden] in
            let engine = LocalFileSystemEngine()
            var loaded: [LoadedFolder] = []
            var untagged: [Int] = []
            for (idx, dirPath) in chain.enumerated() {
                let raw: [FileEntry]; let err: String?
                do { raw = try engine.contents(of: URL(fileURLWithPath: dirPath), includeHidden: showHidden); err = nil }
                catch { raw = []; err = error.localizedDescription }
                let (sorted, tagsAreComplete) = FinderTagLoader.loadQuickly(
                    FileEntry.sort(raw, key: sortKey, ascending: sortAscending), in: URL(fileURLWithPath: dirPath), known: knownTags
                )
                if !tagsAreComplete { untagged.append(idx) }
                loaded.append(LoadedFolder(path: dirPath, entries: sorted, error: err))
            }
            await MainActor.run { [weak self, loaded] in
                guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
                if skipsUnchanged, self.pendingContext == self.selectionContext, loaded == self.renderedFolders {
                    // The pane still needs the result for its status bar and error state.
                    self.onActiveColumnLoaded?(self.activeColumnCount, self.activeColumnTotal, loaded.last?.error)
                } else {
                    self.render(loadedColumns: loaded)
                }
            }
            var hasNewTags = false
            for idx in untagged {
                guard let tagged = FinderTagLoader.loadAll(loaded[idx].entries) else { return }
                if tagged != loaded[idx].entries { loaded[idx].entries = tagged; hasNewTags = true }
            }
            guard hasNewTags else { return }
            await MainActor.run { [weak self, loaded] in
                guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
                self.render(loadedColumns: loaded)
            }
        }
        loadTask = task
        return task
    }

    private func render(loadedColumns: [LoadedFolder]) {
        let previousContext = selectionContext
        selectionContext = pendingContext
        let isSameFolder = pendingContext?.isSameFolder(as: previousContext) == true && columns.last?.directoryPath == currentPath
        let liveSelected = isSameFolder ? activeColumnSelectedEntries().map(\.path) : []
        let offsets = isSameFolder ? columns.map(\.scrollOffset) : []
        let previousX = scrollView.contentView.bounds.origin.x
        let requested = requestedSelectionProvider?()
        let targetPath = requested?.target
        let remembered = isSameFolder ? [] : requested?.remembered ?? []
        var restoreMode = SelectionRestoreMode.explicit(path: nil)
        let focusedColumn = isSameFolder ? columns.firstIndex { $0.hasFocus() } : nil
        reusablePreview = previewView
        defer { reusablePreview = nil }
        renderedFolders = loadedColumns
        columnsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        columns = []
        previewView = nil; previewDivider = nil
        selectedFile = nil

        var activeCounts: (Int, Int, String?)?
        for (idx, item) in loadedColumns.enumerated() {
            let isCurrent = idx == loadedColumns.count - 1
            let sidecarBase = SidecarAndLockFilter.filter(item.entries, foldSidecars: foldSidecars)
            let diffBase = (isCurrent && hideIdenticalInCompare)
                ? sidecarBase.filter { activeDiffBadges[DirectoryDiff.canonicalKey($0.name)] != .identical }
                : sidecarBase
            let versioned = VersionStackGrouper.fold(
                diffBase,
                foldOlderVersions: foldOlderVersions,
                expandedKeys: isCurrent ? expandedVersionKeys : []
            )
            let base = versioned.visibleEntries
            let displayed = isCurrent ? FolderEntryFilter.filter(base, query: activeFilterQuery) : base
            if isCurrent {
                activeColumnAllEntries = item.entries
                activeFoldedVersionCount = versioned.totalFoldedCount
                activeCounts = (displayed.count, base.count, item.error)
                activeColumnCount = displayed.count; activeColumnTotal = base.count
                restoreMode = SelectionRestorer.mode(
                    targetPath: targetPath, liveSelected: liveSelected, visibleEntries: displayed,
                    isSameFolder: isSameFolder, remembered: remembered
                )
            }
            let col = DirectoryColumnView(directoryPath: item.path, entries: displayed, selectedPath: isCurrent ? nil : loadedColumns[idx + 1].path)
            if isCurrent, !restoreMode.paths.isEmpty { col.selectPaths(restoreMode.paths, reveal: false) }
            col.officeLockedKeys = SidecarAndLockFilter.officeLockedKeys(in: item.entries)
            col.bookmarkStates = bookmarkStates
            col.foldedVersionCounts = versioned.foldedCountByPath
            col.expandedVersionPaths = versioned.expandedPaths
            if isCurrent {
                col.recentChangeKeys = recentChangeKeys
                col.diffBadges = activeDiffBadges
            }
            col.onActivate = { [weak self] in self?.onActivatePane?() }
            col.onSelectEntries = { [weak self] items in self?.handleSelection(entries: items, inColumnAt: idx, isCurrentColumn: isCurrent) }
            col.onDoubleClickEntries = { [weak self] items in self?.onOpenEntries?(items) }
            col.onLeftArrow = { [weak self] in
                guard let self, let parent = DirectoryHistory.parentPath(of: self.currentPath) else { return }
                self.onNavigate?(parent)
            }
            col.onRightArrow = { [weak self] entry in
                guard let self, let entry, entry.isTraversableDirectory else { return }
                self.onNavigate?(entry.path)
            }
            col.onEscape = { [weak self] in self?.onEscape?() ?? false }
            col.onDropFiles = { [weak self] sources, dest, action in self?.onDropFiles?(sources, dest, action) }
            if isCurrent {
                col.onToggleVersionStack = { [weak self] entry in self?.onToggleVersionStack?(entry) }
            }
            col.contextMenuProvider = { [weak self] entries in self?.contextMenuProvider?(entries) ?? NSMenu() }
            columnsStack.addArrangedSubview(col)
            col.heightAnchor.constraint(equalTo: columnsStack.heightAnchor).isActive = true
            columns.append(col)

            if !isCurrent {
                let divider = FmgrTheme.hairlineView(horizontal: false)
                columnsStack.addArrangedSubview(divider)
                divider.heightAnchor.constraint(equalTo: columnsStack.heightAnchor).isActive = true
            }

            if isCurrent { syncPreviewWithActiveSelection() }
        }

        if let focusedColumn, columns.indices.contains(focusedColumn) { columns[focusedColumn].focus() }
        if SelectionRestorer.replacementAnchor(current: targetPath, liveSelected: isSameFolder ? liveSelected : remembered, surviving: restoreMode.paths) != nil {
            onSelectionChange?(activeColumnSelectedEntries())
        }
        if let activeCounts {
            onActiveColumnLoaded?(activeCounts.0, activeCounts.1, activeCounts.2)
        }
        updateTrailingColumnWidth()
        view.layoutSubtreeIfNeeded()
        let maxX = max(0, (scrollView.documentView?.frame.width ?? 0) - scrollView.contentView.bounds.width)
        let keepsScroll = isSameFolder && !restoreMode.isExplicit
        for (column, offset) in zip(columns, offsets) { column.scrollOffset = offset }
        if !keepsScroll || previousContext != selectionContext { columns.last?.revealSelection() }
        scrollView.contentView.scroll(to: NSPoint(x: keepsScroll ? min(previousX, maxX) : maxX, y: 0))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }
}

private final class ColumnDocView: NSView { nonisolated override var isFlipped: Bool { true } }
