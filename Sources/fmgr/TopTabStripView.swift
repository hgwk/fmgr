import AppKit
import FmgrCore

/// Chrome-style 40pt top tab strip sitting beside the native macOS traffic lights.
@MainActor
final class TopTabStripView: NSView {
    static let height: CGFloat = 40
    static let tabDragType = NSPasteboard.PasteboardType("com.hgwk.fmgr.tab-id")

    private let listButton = StripButton()
    private let scrollView = NSScrollView()
    private let contentHost = StripDocView()
    private let tabsStack = NSStackView()
    private let newTabButton = StripButton()
    let workspaceButton = TopTabWorkspaceButton()
    private let insertionIndicator = NSView()
    private var rowCenterYConstraint: NSLayoutConstraint?
    private var insertionXConstraint: NSLayoutConstraint?
    private var tabViews: [TopTabItemView] = []
    private var currentPane: PaneState?
    private var canReopenClosed = false
    private nonisolated(unsafe) var windowObservers: [Any] = []

    var onSelectTab: ((UUID) -> Void)?
    var onCloseTab: ((UUID) -> Void)?
    var onResetPin: ((UUID) -> Void)?
    var onTogglePin: ((UUID) -> Void)?
    var onDuplicateTab: ((String) -> Void)?
    var onOpenInOtherPane: ((String) -> Void)?
    var onCloseOtherTabs: ((UUID) -> Void)?
    var onReopenClosed: (() -> Void)?
    var onNewTab: (() -> Void)?
    var onMoveTab: ((UUID, Int) -> Void)?
    var onDropFilesToTab: (([URL], URL, DropAction) -> Void)?

    override init(frame frameRect: NSRect) { super.init(frame: frameRect); setup() }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    deinit { for observer in windowObservers { NotificationCenter.default.removeObserver(observer) } }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }

    func update(pane: PaneState, canReopenClosed: Bool) {
        currentPane = pane
        self.canReopenClosed = canReopenClosed
        tabsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        tabViews = []

        let canClose = pane.tabs.count > 1
        let pinned = pane.pinnedTabs
        let regular = pane.regularTabs

        for (idx, tab) in pinned.enumerated() {
            appendTabView(tab: tab, paneIndex: idx, isActive: tab.id == pane.activeTabID, canClose: canClose)
        }
        if !pinned.isEmpty && !regular.isEmpty {
            let sep = FmgrTheme.hairlineView(horizontal: false)
            sep.heightAnchor.constraint(equalToConstant: 14).isActive = true
            tabsStack.addArrangedSubview(sep)
        }
        for (offset, tab) in regular.enumerated() {
            appendTabView(tab: tab, paneIndex: pinned.count + offset, isActive: tab.id == pane.activeTabID, canClose: canClose)
        }
        tabsStack.addArrangedSubview(newTabButton)
        needsLayout = true
    }

    private func appendTabView(tab: TabState, paneIndex: Int, isActive: Bool, canClose: Bool) {
        let item = TopTabItemView(tab: tab, paneIndex: paneIndex, isActive: isActive, canClose: canClose)
        item.onSelect = { [weak self] in self?.onSelectTab?(tab.id) }
        item.onClose = { [weak self] in self?.onCloseTab?(tab.id) }
        item.onResetPin = { [weak self] in self?.onResetPin?(tab.id) }
        item.onDropFiles = { [weak self] sources, dest, action in self?.onDropFilesToTab?(sources, dest, action) }
        item.menuProvider = { [weak self] in
            guard let self else { return NSMenu() }
            return ContextMenuBuilder.tabMenu(
                isPinned: tab.isPinned,
                isAwayFromPin: tab.isPinned && !tab.isAtPinnedHome,
                canClose: canClose,
                canReopenClosed: self.canReopenClosed,
                resetPin: { [weak self] in self?.onResetPin?(tab.id) },
                togglePin: { [weak self] in self?.onTogglePin?(tab.id) },
                duplicate: { [weak self] in self?.onDuplicateTab?(tab.currentPath) },
                openInOtherPane: { [weak self] in self?.onOpenInOtherPane?(tab.currentPath) },
                close: { [weak self] in self?.onCloseTab?(tab.id) },
                closeOthers: { [weak self] in self?.onCloseOtherTabs?(tab.id) },
                reopenClosed: { [weak self] in self?.onReopenClosed?() }
            )
        }
        tabsStack.addArrangedSubview(item)
        tabViews.append(item)
    }

    private func setup() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true
        registerForDraggedTypes([Self.tabDragType])

        listButton.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Open Tabs")
        listButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        listButton.isBordered = false
        listButton.contentTintColor = FmgrTheme.secondaryInk
        listButton.toolTip = "List Open Tabs"
        listButton.target = self
        listButton.action = #selector(tabListClicked)
        listButton.translatesAutoresizingMaskIntoConstraints = false
        listButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        listButton.heightAnchor.constraint(equalToConstant: 24).isActive = true

        newTabButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "New Tab")
        newTabButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
        newTabButton.isBordered = false
        newTabButton.contentTintColor = FmgrTheme.secondaryInk
        newTabButton.toolTip = "New Tab (⌘T)"
        newTabButton.target = self
        newTabButton.action = #selector(newTabClicked)
        newTabButton.translatesAutoresizingMaskIntoConstraints = false
        newTabButton.widthAnchor.constraint(equalToConstant: 26).isActive = true
        newTabButton.heightAnchor.constraint(equalToConstant: 26).isActive = true

        tabsStack.orientation = .horizontal
        tabsStack.alignment = .centerY
        tabsStack.spacing = 4
        tabsStack.translatesAutoresizingMaskIntoConstraints = false

        contentHost.translatesAutoresizingMaskIntoConstraints = false
        contentHost.addSubview(tabsStack)

        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.backgroundColor = .clear
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.documentView = contentHost
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        insertionIndicator.wantsLayer = true
        insertionIndicator.layer?.cornerRadius = 1
        insertionIndicator.isHidden = true
        insertionIndicator.translatesAutoresizingMaskIntoConstraints = false

        let row = NSStackView(views: [listButton, scrollView, workspaceButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.setCustomSpacing(8, after: scrollView)
        row.translatesAutoresizingMaskIntoConstraints = false

        addSubview(row)
        addSubview(insertionIndicator)

        let centerY = row.centerYAnchor.constraint(equalTo: centerYAnchor)
        rowCenterYConstraint = centerY
        let insertX = insertionIndicator.leadingAnchor.constraint(equalTo: leadingAnchor)
        insertionXConstraint = insertX

        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 82),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            centerY,
            scrollView.heightAnchor.constraint(equalToConstant: 32),

            tabsStack.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            tabsStack.trailingAnchor.constraint(lessThanOrEqualTo: contentHost.trailingAnchor),
            tabsStack.centerYAnchor.constraint(equalTo: contentHost.centerYAnchor),
            contentHost.heightAnchor.constraint(equalTo: scrollView.heightAnchor),
            contentHost.widthAnchor.constraint(greaterThanOrEqualTo: scrollView.widthAnchor),

            insertX,
            insertionIndicator.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            insertionIndicator.widthAnchor.constraint(equalToConstant: 2),
            insertionIndicator.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        windowObservers.removeAll()
        guard let window else { return }
        for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification] {
            let token = NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.alignRowWithTrafficLights() }
            }
            windowObservers.append(token)
        }
        alignRowWithTrafficLights()
    }

    override func layout() {
        super.layout()
        alignRowWithTrafficLights()
    }

    func alignRowWithTrafficLights() {
        guard let window, let closeButton = window.standardWindowButton(.closeButton) else { return }
        let targetY = convert(CGPoint(x: closeButton.bounds.midX, y: closeButton.bounds.midY), from: closeButton).y
        let offset = targetY - bounds.midY
        guard abs((rowCenterYConstraint?.constant ?? 0) - offset) > 0.25 && abs(offset) < 20 else { return }
        rowCenterYConstraint?.constant = offset
    }

    nonisolated override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = NSColor.clear.cgColor
        insertionIndicator.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobalt, for: effectiveAppearance)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard let target = resolveTabInsertion(from: sender) else {
            insertionIndicator.isHidden = true; return []
        }
        insertionXConstraint?.constant = target.indicatorX
        insertionIndicator.isHidden = false
        return .move
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { insertionIndicator.isHidden = true }
    override func draggingEnded(_ sender: any NSDraggingInfo) { insertionIndicator.isHidden = true }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        insertionIndicator.isHidden = true
        guard let target = resolveTabInsertion(from: sender) else { return false }
        onMoveTab?(target.draggedID, target.insertionIndex)
        return true
    }

    private func resolveTabInsertion(from sender: any NSDraggingInfo) -> (draggedID: UUID, insertionIndex: Int, indicatorX: CGFloat)? {
        guard let raw = sender.draggingPasteboard.string(forType: Self.tabDragType),
              let draggedID = UUID(uuidString: raw),
              let pane = currentPane,
              let dragged = pane.tabs.first(where: { $0.id == draggedID }) else { return nil }
        let pinnedCount = pane.tabs.filter(\.isPinned).count
        let lower = dragged.isPinned ? 0 : pinnedCount
        let upper = dragged.isPinned ? pinnedCount : pane.tabs.count
        let dropPoint = convert(sender.draggingLocation, from: nil)

        var insertion = lower
        var indicatorX: CGFloat = 0
        let groupViews = tabViews.filter { $0.paneIndex >= lower && $0.paneIndex < upper }
        for (offset, tv) in groupViews.enumerated() {
            let rect = convert(tv.bounds, from: tv)
            if dropPoint.x < rect.midX {
                insertion = lower + offset
                indicatorX = rect.minX - 2
                return (draggedID, insertion, indicatorX)
            }
            indicatorX = rect.maxX + 1
            insertion = lower + offset + 1
        }
        return (draggedID, insertion, indicatorX)
    }

    @objc private func tabListClicked() {
        guard let pane = currentPane else { return }
        let menu = NSMenu()
        for (idx, tab) in pane.tabs.enumerated() {
            let prefix = tab.isPinned ? "📌 " : ""
            let hint = idx < 8 ? "   ⌘\(idx + 1)" : (idx == pane.tabs.count - 1 ? "   ⌘9" : "")
            let item = MenuActionItem(title: "\(prefix)\(tab.title)\(hint)") { [weak self] in
                self?.onSelectTab?(tab.id)
            }
            item.state = tab.id == pane.activeTabID ? .on : .off
            item.toolTip = tab.currentPath
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "New Tab   ⌘T", symbol: "plus") { [weak self] in self?.onNewTab?() })
        let reopen = MenuActionItem(title: "Reopen Closed Tab   ⇧⌘T", symbol: "arrow.counterclockwise") { [weak self] in self?.onReopenClosed?() }
        reopen.isEnabled = canReopenClosed
        menu.addItem(reopen)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: listButton.bounds.height + 4), in: listButton)
    }

    @objc private func newTabClicked() { onNewTab?() }
}

@MainActor
private final class StripButton: NSButton {
    override var mouseDownCanMoveWindow: Bool { false }
}

@MainActor
private final class StripDocView: NSView {
    nonisolated override var isFlipped: Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}
