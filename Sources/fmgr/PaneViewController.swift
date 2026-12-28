import AppKit
import FmgrCore

@MainActor
final class PaneViewController: NSViewController {
    let side: PaneSide
    let session: SessionController
    let cardView = PaneCardView()
    let miniHeader = NSView()
    let miniHeaderSeparator = FmgrTheme.hairlineView(horizontal: true)
    let miniIcon = NSImageView()
    let miniTitleLabel = NSTextField(labelWithString: "")
    let miniCountLabel = NSTextField(labelWithString: "")
    let closeSplitButton = NSButton()
    var miniHeaderHeightConstraint: NSLayoutConstraint!
    var cardTopConstraint, cardBottomConstraint: NSLayoutConstraint!
    var statusLeadingConstraint, activityLEDTrailingConstraint: NSLayoutConstraint!
    let findBar = FindBarView()
    var findBarHeightConstraint: NSLayoutConstraint!
    let contentHost = NSView()
    let statusLabel = NSTextField(labelWithString: "")
    let pathLabel = NSTextField(labelWithString: "")
    let activityLED = AgentActivityLED()

    let listVC = ListViewController()
    let columnVC = ColumnViewController()
    let gridVC = GridViewController()
    private var watcher: DirectoryWatcher?

    var entries: [FileEntry] = []
    var displayedEntries: [FileEntry] = []
    var findQuery = ""
    var preFindSelectedPath: String?
    var transientStatusWork: DispatchWorkItem?
    var changeTracker = RecentChangeTracker()
    var changeExpiryWork: DispatchWorkItem?
    var lastReloadWasFromWatcher = false
    var foldedSidecarCount = 0
    var foldedVersionCount = 0
    var expandedVersionKeys: Set<VersionKey> = []
    var diffBadges: [String: DiffBadge] = [:]
    var hideIdenticalInCompare = false
    private var lastLoadedFoldSidecars: Bool?
    private var lastLoadedFoldOlderVersions: Bool?
    private var lastLoadedPath: String?
    private var lastLoadedShowHidden: Bool?
    private var lastLoadedViewMode: ViewMode?
    private var lastLoadedSort: (key: FileSortKey, ascending: Bool)?
    private var loadGeneration = 0
    var loadError: String?

    var onActivatePane: ((PaneSide) -> Void)?
    var onCloseSplit: (() -> Void)?
    var onFilesChanged: (() -> Void)?
    var onOpenInOtherPane: ((URL) -> Void)?
    var onCopyToOtherPane: (([URL]) -> Void)?
    var onMoveToOtherPane: (([URL]) -> Void)?
    var onAddToStash: (([URL]) -> Void)?
    var onEntriesLoaded: (() -> Void)?
    var onQuickLook: (([URL]) -> Void)?
    var onSelectionUpdated: (([URL]) -> Void)?
    var onActivityLEDClick: ((AgentActivityLED) -> Void)?
    var onSendToTerminalPane: (([URL]) -> Void)?
    var onOpenInTerminalSplit: ((URL) -> Void)?
    var onRecordUndo: ((FileUndoAction) -> Void)?

    private let sizeFormatter: ByteCountFormatter = {
        let fmt = ByteCountFormatter(); fmt.countStyle = .file; return fmt
    }()

    init(side: PaneSide, session: SessionController) {
        self.side = side
        self.session = session
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func loadView() {
        let root = PaneRootView()
        root.onClickInside = { [weak self] in
            guard let self else { return }
            self.onActivatePane?(self.side)
        }
        view = root
        buildLayout()
        wireCallbacks()
        activityLED.onClick = { [weak self] led in
            self?.onActivityLEDClick?(led)
        }
        watcher = DirectoryWatcher { [weak self] in
            self?.reloadCurrentDirectory(force: true, fromWatcher: true)
        }
    }

    func setShowInlineColumnPreview(_ show: Bool) {
        columnVC.showInlinePreview = show
    }

    func focusContent() {
        guard let tab = session.activeTab(in: side) else { return }
        switch tab.viewMode {
        case .list: listVC.focus()
        case .column: columnVC.focus()
        case .grid: gridVC.focus()
        }
    }

    func pulseAgentActivity(kind: AgentActivityLED.Kind, summary: String) {
        activityLED.pulse(kind: kind, summary: summary)
        if kind == .action {
            showTransientStatus("CLI: \(summary)", duration: 2.2)
        }
    }

    func syncFromSession(forceReload: Bool = false) {
        let pane = session.pane(for: side)
        guard let tab = pane.activeTab else { return }
        let isActivePane = session.activePaneSide == side
        let splitActive = session.activeWorkspace.splitEnabled

        miniHeader.isHidden = !splitActive
        miniHeaderSeparator.isHidden = true
        miniHeaderHeightConstraint.constant = splitActive ? 34 : 0
        miniTitleLabel.stringValue = tab.title
        miniTitleLabel.textColor = isActivePane ? .labelColor : FmgrTheme.secondaryInk
        miniIcon.contentTintColor = isActivePane ? FmgrTheme.cobalt : FmgrTheme.secondaryInk
        miniCountLabel.stringValue = pane.tabs.count > 1 ? "\(pane.tabs.count) tabs" : ""
        closeSplitButton.isHidden = side == .left
        applySplitCardAppearance(splitActive: splitActive, isActivePane: isActivePane)
        syncBookmarkedKeys(from: session.activeWorkspace)
        listVC.currentDirectoryPath = tab.currentPath
        gridVC.currentDirectoryPath = tab.currentPath
        pathLabel.stringValue = VisitHistory.compactPath(tab.currentPath)

        swapContentViewIfNeeded(tab.viewMode)
        watcher?.watch(path: tab.currentPath)

        let foldChanged = lastLoadedFoldSidecars != session.isFoldingSidecars
            || lastLoadedFoldOlderVersions != session.isFoldingOlderVersions
        columnVC.foldSidecars = session.isFoldingSidecars
        columnVC.foldOlderVersions = session.isFoldingOlderVersions
        columnVC.expandedVersionKeys = expandedVersionKeys
        let sortChanged = lastLoadedSort?.key != tab.sortKey || lastLoadedSort?.ascending != tab.sortAscending
        let needsReload = forceReload
            || lastLoadedPath != tab.currentPath
            || lastLoadedShowHidden != tab.showHidden
            || lastLoadedViewMode != tab.viewMode
            || ((foldChanged || sortChanged) && tab.viewMode == .column)

        if needsReload {
            if lastLoadedPath != nil && lastLoadedPath != tab.currentPath {
                expandedVersionKeys.removeAll(); columnVC.expandedVersionKeys = []
                resetFindBarForNavigation()
            }
            reloadCurrentDirectory(force: true)
        } else if tab.viewMode == .list || tab.viewMode == .grid {
            lastLoadedFoldSidecars = session.isFoldingSidecars
            lastLoadedFoldOlderVersions = session.isFoldingOlderVersions; lastLoadedSort = (tab.sortKey, tab.sortAscending)
            entries = FileEntry.sort(entries, key: tab.sortKey, ascending: tab.sortAscending)
            applyCurrentFilter(preferredSelection: tab.selectedPath)
        }
    }

    func reloadCurrentDirectory(force: Bool = false, fromWatcher: Bool = false) {
        guard let tab = session.activeTab(in: side) else { return }
        if !force && lastLoadedPath == tab.currentPath && lastLoadedShowHidden == tab.showHidden { return }
        lastLoadedPath = tab.currentPath
        lastLoadedShowHidden = tab.showHidden
        lastLoadedViewMode = tab.viewMode
        lastLoadedFoldSidecars = session.isFoldingSidecars
        lastLoadedFoldOlderVersions = session.isFoldingOlderVersions; lastLoadedSort = (tab.sortKey, tab.sortAscending)
        lastReloadWasFromWatcher = fromWatcher
        loadError = nil

        if tab.viewMode == .column {
            columnVC.reload(path: tab.currentPath, sortKey: tab.sortKey, ascending: tab.sortAscending, showHidden: tab.showHidden, selectedPath: tab.selectedPath)
            statusLabel.stringValue = DirectoryHistory.displayTitle(for: tab.currentPath)
            statusLabel.textColor = FmgrTheme.secondaryInk
            return
        }

        loadGeneration += 1
        let generation = loadGeneration
        let targetURL = URL(fileURLWithPath: tab.currentPath)
        let includeHidden = tab.showHidden, sortKey = tab.sortKey, ascending = tab.sortAscending, selectedPath = tab.selectedPath
        let dirPath = tab.currentPath

        Task.detached(priority: .userInitiated) {
            do {
                let raw = try LocalFileSystemEngine().contents(of: targetURL, includeHidden: includeHidden)
                let sorted = FileEntry.sort(raw, key: sortKey, ascending: ascending)
                await MainActor.run { [weak self] in
                    guard let self, self.loadGeneration == generation else { return }
                    self.entries = sorted
                    self.loadError = nil
                    self.applyCurrentFilter(preferredSelection: selectedPath)
                    self.applyRecentChanges(directory: dirPath, entries: sorted, fromWatcher: fromWatcher)
                    self.onEntriesLoaded?()
                    let selected = self.selectedEntries()
                    if !selected.isEmpty { self.onSelectionUpdated?(selected.map(\.url)) }
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self, self.loadGeneration == generation else { return }
                    self.entries = []
                    self.displayedEntries = []
                    self.loadError = error.localizedDescription
                    self.findBar.updateCount(matched: 0, total: 0, hasQuery: self.isFiltering)
                    if tab.viewMode == .grid {
                        self.gridVC.update(entries: [], selectedPath: nil, emptyMessage: error.localizedDescription)
                    } else {
                        self.listVC.update(entries: [], sortKey: sortKey, ascending: ascending, selectedPath: nil, emptyMessage: error.localizedDescription)
                    }
                    self.statusLabel.stringValue = error.localizedDescription
                    self.statusLabel.textColor = .systemOrange
                }
            }
        }
    }

    override func selectAll(_ sender: Any?) { selectAllEntries() }

    func selectedEntries() -> [FileEntry] {
        guard let tab = session.activeTab(in: side) else { return [] }
        switch tab.viewMode {
        case .list: return listVC.selectedEntries()
        case .column: return columnVC.selectedEntries()
        case .grid: return gridVC.selectedEntries()
        }
    }

    func selectedURLsOrCurrentDirectory() -> [URL] {
        let selected = selectedEntries().map(\.url)
        if !selected.isEmpty { return selected }
        guard let path = session.activeTab(in: side)?.currentPath else { return [] }
        return [URL(fileURLWithPath: path)]
    }

    private func swapContentViewIfNeeded(_ mode: ViewMode) {
        let targetVC: NSViewController
        switch mode {
        case .list: targetVC = listVC
        case .column: targetVC = columnVC
        case .grid: targetVC = gridVC
        }
        if contentHost.subviews.first === targetVC.view { return }
        children.forEach { $0.removeFromParent() }
        contentHost.subviews.forEach { $0.removeFromSuperview() }
        addChild(targetVC)
        targetVC.view.translatesAutoresizingMaskIntoConstraints = false
        contentHost.addSubview(targetVC.view)
        NSLayoutConstraint.activate([
            targetVC.view.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            targetVC.view.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            targetVC.view.topAnchor.constraint(equalTo: contentHost.topAnchor),
            targetVC.view.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),
        ])
    }

    func updateStatusBar(entries: [FileEntry], selected: [FileEntry]) {
        if let loadError {
            statusLabel.stringValue = loadError; statusLabel.textColor = .systemOrange; return
        }
        statusLabel.textColor = FmgrTheme.secondaryInk
        let totalVisible = session.activeTab(in: side)?.viewMode == .column ? columnVC.activeColumnCount : entries.count
        if selected.isEmpty {
            if isFiltering {
                statusLabel.stringValue = "\(entries.count) of \(self.entries.count) items"
            } else {
                let totalFolded = foldedSidecarCount + foldedVersionCount
                let foldedNote = totalFolded > 0 ? " (\(totalFolded) folded)" : ""
                statusLabel.stringValue = "\(totalVisible) \(totalVisible == 1 ? "item" : "items")\(foldedNote)"
            }
        } else if selected.count == 1 {
            let item = selected[0]
            statusLabel.stringValue = item.size.map { "\(item.name) — \(sizeFormatter.string(fromByteCount: $0))" } ?? "\(item.name) — \(item.kind)"
        } else {
            let summary = SelectionSummary.from(entries: selected)
            let base = totalVisible >= selected.count
                ? "\(summary.totalCount) of \(totalVisible) items selected"
                : "\(summary.totalCount) items selected"
            statusLabel.stringValue = summary.fileCount > 0
                ? "\(base) — \(sizeFormatter.string(fromByteCount: summary.totalFileBytes))"
                : base
        }
    }

    func openEntries(_ items: [FileEntry]) {
        for item in items where item.isTraversableDirectory {
            session.navigate(to: item.path, in: side); return
        }
        for item in items { NSWorkspace.shared.open(item.url) }
    }
}
