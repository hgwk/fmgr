import AppKit
import FmgrCore
import Quartz

@MainActor
final class WindowRuntimeState {
    var stash = StashState()
    var undoStack = FileUndoStack()
    var undoHistoryStore: FileUndoHistoryStore?
    var pendingUndoActions: [FileUndoAction] = []
    var isUndoBusy = false
    var isCompareEnabled = false
    var compareDifferencesOnly = false
    var compareRecursive = false
    var compareGeneration = 0
    var recursiveCompareFlight = SingleFlightReload()
    var recursiveComparePaths: [String] = []
    var compareSnapshot: ComparePathSnapshot?
    var compareLoadedPanes: [PaneSide: PaneLoadStamp] = [:]
    var lastDiffSummary: DiffSummary?
    var lastRecursiveDiffSummary: RecursiveDiffSummary?
    var leftDiffBadges: [String: DiffBadge] = [:]
    var rightDiffBadges: [String: DiffBadge] = [:]
    var liveStateDebounceWork: DispatchWorkItem?
    var sharingPicker: NSSharingServicePicker?
}

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {
    let session: SessionController
    let isPrimary: Bool
    let runtimeState = WindowRuntimeState()
    var onNewWindow: ((MainWindowController) -> Void)?
    var onWindowClosed: ((MainWindowController) -> Void)?
    let tabStrip = TopTabStripView()
    let chromeBar = UnifiedChromeBarView()
    let rootSplitVC = FloatingHostSplitViewController()
    let sidebarVC: SidebarViewController
    let dualPaneVC: DualPaneViewController
    let inspectorVC = InspectorViewController()
    var sidebarSplitItem: NSSplitViewItem!
    var mainSplitItem: NSSplitViewItem!
    var inspectorSplitItem: NSSplitViewItem!
    private var lastSplitEnabled = false
    var savedSinglePaneMainWidth: Double?
    /// Widths after the latest layout; `nil` until the initial widths are applied, which also blocks saving.
    var lastPanelWidths: PanelWidths?
    let quickLook = QuickLookCoordinator()
    lazy var quickJump = QuickJumpPanelController(session: session)
    nonisolated(unsafe) var keyMonitor: Any?

    init(session: SessionController, isPrimary: Bool = true) {
        self.session = session
        self.isPrimary = isPrimary
        self.sidebarVC = SidebarViewController(session: session)
        self.dualPaneVC = DualPaneViewController(session: session)

        let window = NSWindow(
            contentRect: NSRect(x: 120, y: 120, width: 1220, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 780, height: 480)
        window.title = "fmgr"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unifiedCompact
        window.toolbar = NSToolbar(identifier: "fmgr.unified")
        window.isOpaque = false
        window.backgroundColor = .clear
        window.tabbingMode = .disallowed
        super.init(window: window)

        window.delegate = self
        configureContent(on: window)
        if isPrimary { restoreWindowFrame(on: window) }
        lastSplitEnabled = session.activeWorkspace.splitEnabled
        wireCallbacks()
        installKeyMonitor()
        syncAll(forceReload: true)
        dualPaneVC.activePaneVC.focusContent()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    deinit {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    /// Above main (250) so window resizes go to main, but below divider drags (490): at `.defaultHigh`
    /// neither the mouse nor `setPosition` can move a divider.
    private static let panelHoldingPriority = NSLayoutConstraint.Priority(260)

    /// `canCollapse` is off because it only governs drag-to-collapse, which would bypass the session's visibility flags.
    private func configureContent(on window: NSWindow) {
        let sidebarItem = NSSplitViewItem(viewController: sidebarVC)
        sidebarItem.minimumThickness = 200; sidebarItem.maximumThickness = 314
        sidebarItem.holdingPriority = Self.panelHoldingPriority
        sidebarItem.canCollapse = false
        sidebarItem.isCollapsed = !session.isSidebarVisible
        rootSplitVC.addSplitViewItem(sidebarItem)
        sidebarSplitItem = sidebarItem

        let mainItem = NSSplitViewItem(viewController: dualPaneVC)
        mainItem.minimumThickness = session.activeWorkspace.splitEnabled ? 600 : 360
        rootSplitVC.addSplitViewItem(mainItem)
        mainSplitItem = mainItem

        let inspectorItem = NSSplitViewItem(viewController: inspectorVC)
        inspectorItem.minimumThickness = 286; inspectorItem.maximumThickness = 394
        inspectorItem.holdingPriority = Self.panelHoldingPriority
        inspectorItem.canCollapse = false
        inspectorItem.isCollapsed = !session.isInspectorVisible
        rootSplitVC.addSplitViewItem(inspectorItem)
        inspectorSplitItem = inspectorItem
        rootSplitVC.onDoubleClickDivider = { [weak self] index in self?.resetPanelWidth(atDivider: index) }

        dualPaneVC.setShowInlineColumnPreview(inspectorItem.isCollapsed)

        let container = ChassisBarView()
        let glassBackdrop = WindowGlassBackdropView()
        let splitHost = rootSplitVC.view
        // Observe only after `view` loads: `loadView` replaces the controller's original split view.
        NotificationCenter.default.addObserver(
            self, selector: #selector(panelSplitDidResize(_:)),
            name: NSSplitView.didResizeSubviewsNotification, object: rootSplitVC.splitView
        )
        splitHost.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(glassBackdrop)
        container.addSubview(tabStrip)
        container.addSubview(chromeBar)
        container.addSubview(splitHost)
        NSLayoutConstraint.activate([
            glassBackdrop.leadingAnchor.constraint(equalTo: container.leadingAnchor), glassBackdrop.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            glassBackdrop.topAnchor.constraint(equalTo: container.topAnchor), glassBackdrop.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            tabStrip.leadingAnchor.constraint(equalTo: container.leadingAnchor), tabStrip.trailingAnchor.constraint(equalTo: container.trailingAnchor), tabStrip.topAnchor.constraint(equalTo: container.topAnchor),
            chromeBar.leadingAnchor.constraint(equalTo: container.leadingAnchor), chromeBar.trailingAnchor.constraint(equalTo: container.trailingAnchor), chromeBar.topAnchor.constraint(equalTo: tabStrip.bottomAnchor),
            splitHost.leadingAnchor.constraint(equalTo: container.leadingAnchor), splitHost.trailingAnchor.constraint(equalTo: container.trailingAnchor), splitHost.topAnchor.constraint(equalTo: chromeBar.bottomAnchor), splitHost.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        window.contentView = container
    }

    private func restoreWindowFrame(on window: NSWindow) {
        if let saved = session.snapshot.windowFrame, saved.width >= 600, saved.height >= 400 {
            let rect = NSRect(x: saved.x, y: saved.y, width: saved.width, height: saved.height)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) {
                window.setFrame(rect, display: false); return
            }
        }
        window.center()
    }

    func persistWindowFrame() {
        guard isPrimary, let frame = window?.frame else { return }
        session.setWindowFrame(WindowFrameRecord(x: Double(frame.origin.x), y: Double(frame.origin.y), width: Double(frame.size.width), height: Double(frame.size.height)))
    }

    func updateInspector(explicitURLs: [URL]? = nil) {
        let targets: [URL]
        if let explicitURLs, !explicitURLs.isEmpty { targets = explicitURLs }
        else {
            let selected = dualPaneVC.activePaneVC.selectedEntries().map(\.url)
            if !selected.isEmpty { targets = selected }
            else if let path = session.activeTab()?.currentPath { targets = [URL(fileURLWithPath: path)] }
            else { targets = [] }
        }
        inspectorVC.show(urls: targets, showHidden: session.activeTab()?.showHidden ?? false)
        scheduleLiveStatePublish()
    }

    func syncAll(forceReload: Bool = false) {
        window?.title = "fmgr — \(session.activeWorkspace.displayTitle)"
        let splitEnabled = session.activeWorkspace.splitEnabled
        if splitEnabled != lastSplitEnabled {
            applySplitWindowResize(opening: splitEnabled); lastSplitEnabled = splitEnabled
        } else if splitEnabled {
            ensureWindowWideEnoughForLayout()
        } else {
            mainSplitItem.minimumThickness = CGFloat(SplitResizeCalculator.minSingleMainWidth)
        }

        sidebarSplitItem.isCollapsed = !session.isSidebarVisible
        restorePanelWidthsIfShown()
        tabStrip.update(
            pane: session.pane(for: session.activePaneSide),
            canReopenClosed: !session.activeWorkspace.closedTabs.isEmpty
        )
        tabStrip.workspaceButton.update(
            workspaces: session.snapshot.workspaces,
            activeWorkspaceID: session.snapshot.activeWorkspaceID
        )
        MainMenu.updateWorkspaces(session: session, target: nil)

        if let tab = session.activeTab() {
            chromeBar.update(
                path: tab.currentPath,
                isBookmarked: session.isFolderPinned(tab.currentPath),
                canGoBack: tab.history.canGoBack,
                canGoForward: tab.history.canGoForward,
                viewMode: tab.viewMode,
                showHidden: tab.showHidden,
                splitEnabled: splitEnabled,
                inspectorVisible: !inspectorSplitItem.isCollapsed,
                sidebarVisible: !sidebarSplitItem.isCollapsed
            )
        }

        sidebarVC.reload()
        dualPaneVC.syncFromSession(forceReload: forceReload)
        updateInspector()
        scheduleLiveStatePublish()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        MainMenu.updateWorkspaces(session: session, target: nil)
    }
    func windowDidMove(_ notification: Notification) { persistWindowFrame() }
    func windowDidResize(_ notification: Notification) { persistWindowFrame(); tabStrip.alignRowWithTrafficLights() }
    func windowWillClose(_ notification: Notification) {
        persistWindowFrame()
        session.saveNow()
        runtimeState.liveStateDebounceWork?.cancel()
        if !isPrimary, let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        quickLook.detachIfOwned()
        onWindowClosed?(self)
    }
    override func showWindow(_ sender: Any?) {
        // The first show is the earliest point where secondary windows also have their final frame.
        if lastPanelWidths == nil { applyPanelWidths() }
        super.showWindow(sender)
        tabStrip.alignRowWithTrafficLights()
    }
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { MainActor.assumeIsolated { quickLook.attach(panel: panel) } }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { MainActor.assumeIsolated { quickLook.detach(panel: panel) } }
}
