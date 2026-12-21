import AppKit
import FmgrCore
import Quartz

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {
    let session: SessionController
    let tabStrip = TopTabStripView()
    let chromeBar = UnifiedChromeBarView()
    let rootSplitVC = FloatingHostSplitViewController()
    private let sidebarVC: SidebarViewController
    let dualPaneVC: DualPaneViewController
    private let inspectorVC = InspectorViewController()
    private var sidebarSplitItem: NSSplitViewItem!
    var mainSplitItem: NSSplitViewItem!
    private var inspectorSplitItem: NSSplitViewItem!
    private var lastSplitEnabled = false
    var savedSinglePaneMainWidth: Double?
    private let quickLook = QuickLookCoordinator()
    private lazy var quickJump = QuickJumpPanelController(session: session)
    private nonisolated(unsafe) var keyMonitor: Any?

    init(session: SessionController) {
        self.session = session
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
        restoreWindowFrame(on: window)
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

    private func configureContent(on window: NSWindow) {
        let sidebarItem = NSSplitViewItem(viewController: sidebarVC)
        sidebarItem.minimumThickness = 200; sidebarItem.maximumThickness = 314
        sidebarItem.holdingPriority = .defaultHigh
        sidebarItem.canCollapse = true
        sidebarItem.isCollapsed = !session.isSidebarVisible
        rootSplitVC.addSplitViewItem(sidebarItem)
        sidebarSplitItem = sidebarItem

        let mainItem = NSSplitViewItem(viewController: dualPaneVC)
        mainItem.minimumThickness = session.activeWorkspace.splitEnabled ? 600 : 360
        rootSplitVC.addSplitViewItem(mainItem)
        mainSplitItem = mainItem

        let inspectorItem = NSSplitViewItem(viewController: inspectorVC)
        inspectorItem.minimumThickness = 286; inspectorItem.maximumThickness = 394
        inspectorItem.holdingPriority = .defaultHigh
        inspectorItem.canCollapse = true
        inspectorItem.isCollapsed = !session.isInspectorVisible
        rootSplitVC.addSplitViewItem(inspectorItem)
        inspectorSplitItem = inspectorItem

        dualPaneVC.setShowInlineColumnPreview(inspectorItem.isCollapsed)

        let container = ChassisBarView()
        let glassBackdrop = WindowGlassBackdropView()
        let splitHost = rootSplitVC.view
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
        guard let frame = window?.frame else { return }
        session.setWindowFrame(WindowFrameRecord(x: Double(frame.origin.x), y: Double(frame.origin.y), width: Double(frame.size.width), height: Double(frame.size.height)))
    }

    private func wireCallbacks() {
        session.onChange = { [weak self] in self?.syncAll() }
        wireTabStripCallbacks()
        chromeBar.onToggleSidebar = { [weak self] in self?.toggleSidebarAction(nil) }
        chromeBar.onBack = { [weak self] in _ = self?.session.goBack() }
        chromeBar.onForward = { [weak self] in _ = self?.session.goForward() }
        chromeBar.onReload = { [weak self] in self?.reloadAction(nil) }
        chromeBar.onChangeViewMode = { [weak self] mode in self?.session.setViewMode(mode) }
        chromeBar.onToggleHidden = { [weak self] in self?.session.toggleShowHidden() }
        chromeBar.onToggleSplit = { [weak self] in self?.session.toggleSplit() }
        chromeBar.onToggleInspector = { [weak self] in self?.toggleInspectorAction(nil) }

        chromeBar.omnibox.onNavigate = { [weak self] path in guard let self else { return }; self.session.navigate(to: path, in: self.session.activePaneSide) }
        chromeBar.omnibox.onSubmitNonPath = { [weak self] query in self?.showQuickJump(initialQuery: query) }
        chromeBar.omnibox.onToggleBookmark = { [weak self] in self?.togglePinFolderAction(nil) }
        chromeBar.omnibox.onCancelEdit = { [weak self] in self?.dualPaneVC.activePaneVC.focusContent() }

        sidebarVC.onOpenFolder = { [weak self] path in guard let self else { return }; self.session.openLocationFromShortcut(path: path, in: self.session.activePaneSide) }
        sidebarVC.onOpenFolderNewTab = { [weak self] path in guard let self else { return }; self.session.openTab(path: path, in: self.session.activePaneSide) }
        sidebarVC.onOpenFolderOtherPane = { [weak self] path in self?.dualPaneVC.openInOtherPane(url: URL(fileURLWithPath: path)) }
        sidebarVC.onDropFilesToFolder = { [weak self] sources, dest, action in self?.performExternalDrop(sources: sources, dest: dest, action: action) }
        sidebarVC.onBookmarksAdded = { [weak self] added in self?.dualPaneVC.activePaneVC.showTransientStatus(added > 0 ? "Bookmarked \(added) \(added == 1 ? "folder" : "folders")" : "Already bookmarked") }
        sidebarVC.onCreateBookmarkSection = { [weak self] in self?.promptNewBookmarkSection() }
        sidebarVC.onRenameBookmarkSection = { [weak self] title in self?.promptRenameBookmarkSection(currentTitle: title) }
        sidebarVC.onDeleteBookmarkSection = { [weak self] title in self?.confirmDeleteBookmarkSection(title: title) }

        dualPaneVC.onQuickLook = { [weak self] urls in self?.quickLook.toggle(urls: urls) }
        dualPaneVC.onSelectionUpdated = { [weak self] urls in
            self?.quickLook.update(urls: urls)
            self?.updateInspector(explicitURLs: urls)
        }
        inspectorVC.onQuickLook = { [weak self] urls in self?.quickLook.toggle(urls: urls) }
        inspectorVC.onReveal = { urls in NSWorkspace.shared.activateFileViewerSelecting(urls) }
        inspectorVC.onOpenInTerminal = { urls in
            guard let url = urls.first else { return }
            let folder = LocalFileSystemEngine().directoryExists(at: url) ? url : url.deletingLastPathComponent()
            NSWorkspace.shared.open([folder], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"), configuration: NSWorkspace.OpenConfiguration())
        }
        inspectorVC.onCopyPath = { urls in
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
        }
    }

    private func updateInspector(explicitURLs: [URL]? = nil) {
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

    private func syncAll(forceReload: Bool = false) {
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
        tabStrip.update(
            pane: session.pane(for: session.activePaneSide),
            canReopenClosed: !session.activeWorkspace.closedTabs.isEmpty
        )
        tabStrip.workspaceButton.update(
            workspaces: session.snapshot.workspaces,
            activeWorkspaceID: session.snapshot.activeWorkspaceID
        )
        MainMenu.updateWorkspaces(session: session, target: self)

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

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.window?.isKeyWindow == true else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "p" {
                self.quickJumpAction(nil); return nil
            }
            if flags == .command, let ch = event.charactersIgnoringModifiers, let digit = Int(ch), (1...9).contains(digit) {
                _ = self.session.selectTab(atIndex: digit - 1, in: self.session.activePaneSide, selectLast: digit == 9)
                return nil
            }
            if flags.isEmpty, event.keyCode == 49, !(self.window?.firstResponder is NSTextView) {
                let urls = self.dualPaneVC.activePaneVC.selectedEntries().map(\.url)
                if !urls.isEmpty { self.quickLook.toggle(urls: urls); return nil }
            }
            return event
        }
    }

    func windowDidMove(_ notification: Notification) { persistWindowFrame() }
    func windowDidResize(_ notification: Notification) { persistWindowFrame(); tabStrip.alignRowWithTrafficLights() }
    func windowWillClose(_ notification: Notification) { persistWindowFrame(); session.saveNow() }
    override func showWindow(_ sender: Any?) { super.showWindow(sender); tabStrip.alignRowWithTrafficLights() }
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { MainActor.assumeIsolated { quickLook.attach(panel: panel) } }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { MainActor.assumeIsolated { quickLook.detach(panel: panel) } }

    @objc func newTabAction(_ sender: Any?) { session.openTab(path: session.activeTab()?.currentPath ?? NSHomeDirectory(), in: session.activePaneSide) }
    @objc func closeTabAction(_ sender: Any?) { _ = session.closeTab() }
    @objc func reopenClosedTabAction(_ sender: Any?) { _ = session.reopenClosedTab() }
    @objc func togglePinTabAction(_ sender: Any?) { session.togglePinTab() }
    @objc func togglePinFolderAction(_ sender: Any?) { if let path = session.activeTab()?.currentPath { session.togglePinFolder(path) } }
    @objc func listViewAction(_ sender: Any?) { session.setViewMode(.list) }
    @objc func columnViewAction(_ sender: Any?) { session.setViewMode(.column) }
    @objc func toggleSplitAction(_ sender: Any?) { session.toggleSplit() }
    @objc func toggleSidebarAction(_ sender: Any?) { session.toggleSidebar() }
    @objc func toggleInspectorAction(_ sender: Any?) {
        let nextVisible = inspectorSplitItem.isCollapsed
        inspectorSplitItem.isCollapsed = !nextVisible
        session.setInspectorVisible(nextVisible)
        dualPaneVC.setShowInlineColumnPreview(!nextVisible)
        if nextVisible { ensureWindowWideEnoughForLayout(); updateInspector() }
        syncAll()
    }
    @objc func toggleHiddenAction(_ sender: Any?) { session.toggleShowHidden() }
    @objc func reloadAction(_ sender: Any?) { dualPaneVC.activePaneVC.reloadCurrentDirectory(force: true) }
    @objc func goBackAction(_ sender: Any?) { _ = session.goBack() }
    @objc func goForwardAction(_ sender: Any?) { _ = session.goForward() }
    @objc func goUpAction(_ sender: Any?) { _ = session.goUp() }
    @objc func focusOmniboxAction(_ sender: Any?) { chromeBar.omnibox.beginEditing() }
    @objc func focusLeftPaneAction(_ sender: Any?) { session.setActivePane(.left); dualPaneVC.leftPaneVC.focusContent() }
    @objc func focusRightPaneAction(_ sender: Any?) { session.setActivePane(.right); dualPaneVC.rightPaneVC.focusContent() }
    @objc func newFolderAction(_ sender: Any?) { dualPaneVC.activePaneVC.createNewFolder() }
    @objc func renameAction(_ sender: Any?) { dualPaneVC.activePaneVC.renameSelected() }
    @objc func trashAction(_ sender: Any?) { dualPaneVC.activePaneVC.trashSelected() }
    @objc func copyPathAction(_ sender: Any?) { dualPaneVC.activePaneVC.copyCurrentOrSelectedPaths() }
    @objc func openInTerminalAction(_ sender: Any?) { dualPaneVC.activePaneVC.openInTerminal() }
    @objc func revealInFinderAction(_ sender: Any?) { dualPaneVC.activePaneVC.revealInFinder() }
    @objc func openInOtherPaneAction(_ sender: Any?) { if let first = dualPaneVC.activePaneVC.selectedURLsOrCurrentDirectory().first { dualPaneVC.openInOtherPane(url: first) } }
    @objc func copyToOtherPaneAction(_ sender: Any?) { dualPaneVC.copyToOtherPane(urls: dualPaneVC.activePaneVC.selectedEntries().map(\.url)) }
    @objc func moveToOtherPaneAction(_ sender: Any?) { dualPaneVC.moveToOtherPane(urls: dualPaneVC.activePaneVC.selectedEntries().map(\.url)) }
    @objc func newWorkspaceAction(_ sender: Any?) { promptNewWorkspace() }
    @objc func switchWorkspaceByTag(_ sender: NSMenuItem) { _ = session.selectWorkspace(atIndex: sender.tag) }
    @objc func quickJumpAction(_ sender: Any?) { showQuickJump(initialQuery: "") }
    @objc func findAction(_ sender: Any?) { dualPaneVC.activePaneVC.presentFindBar() }
    @objc func goToFolderAction(_ sender: Any?) { let base = session.activeTab()?.currentPath ?? "/"; showQuickJump(initialQuery: base == "/" ? "/" : base + "/") }

    private func showQuickJump(initialQuery: String) {
        quickJump.present(relativeTo: window, initialQuery: initialQuery) { [weak self] path, destination in
            guard let self else { return }
            switch destination {
            case .activeTab: self.session.openLocationFromShortcut(path: path, in: self.session.activePaneSide)
            case .newTab: self.session.openTab(path: path, in: self.session.activePaneSide)
            case .otherPane: self.dualPaneVC.openInOtherPane(url: URL(fileURLWithPath: path))
            }
            self.dualPaneVC.activePaneVC.focusContent()
        }
    }
}
