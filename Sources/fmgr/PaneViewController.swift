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
    let statusLabel = TransferStatusLabel(labelWithString: "")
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
    var folderSizes = FolderSizeListing()
    var foldedSidecarCount = 0
    var foldedVersionCount = 0
    var expandedVersionKeys: Set<VersionKey> = []
    var diffBadges: [String: DiffBadge] = [:]
    var hideIdenticalInCompare = false
    var lastLoadedFoldSidecars: Bool?
    var lastLoadedFoldOlderVersions: Bool?
    var lastLoadedPath: String?
    var lastLoadedShowHidden: Bool?
    var lastLoadedViewMode: ViewMode?
    var lastLoadedSort: (key: FileSortKey, ascending: Bool)?
    var loadGeneration = 0
    var reloadFlight = SingleFlightReload()
    var heldReload: Task<Void, Never>?
    var loadError: String?

    var onActivatePane: ((PaneSide) -> Void)?
    var onCloseSplit: (() -> Void)?
    var onFilesChanged: (() -> Void)?
    /// Cancelled by the next load, so tags of a folder the user has left are not read to the end.
    var loadTask: Task<Void, Never>?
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

    let sizeFormatter: ByteCountFormatter = {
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
        session.liveSelectionProviders[side] = { [weak self] tab in self?.liveSelection(for: tab) }
        activityLED.onClick = { [weak self] led in
            self?.onActivityLEDClick?(led)
        }
        watcher = DirectoryWatcher { [weak self] in
            self?.reloadAfterChange()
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

        clearFolderSizesIfMoved(to: tab)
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
            entries = FileEntry.sort(entries, key: tab.sortKey, ascending: tab.sortAscending, folderSizes: folderSizes.sortBytes)
            applyCurrentFilter(preferredSelection: tab.selectedPath)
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
}
