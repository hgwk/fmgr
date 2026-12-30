import AppKit
import FmgrCore

@MainActor
final class DirectoryColumnView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    static let minWidth: CGFloat = 236

    let directoryPath: String
    private(set) var entries: [FileEntry]
    var recentChangeKeys: Set<String> = []; var officeLockedKeys: Set<String> = []; var bookmarkStates: [String: BookmarkBadgeState] = [:]
    var diffBadges: [String: DiffBadge] = [:]
    var foldedVersionCounts: [String: Int] = [:]; var expandedVersionPaths: Set<String> = []
    private var widthConstraint: NSLayoutConstraint!
    private let scrollView = ColumnInnerScrollView()
    private let tableView = FileTableView()
    private(set) var suppressSelection = false
    private var selectionBeforeMarquee = IndexSet()

    var onActivate: (() -> Void)?
    var onSelectEntries: (([FileEntry]) -> Void)?
    var onDoubleClickEntries: (([FileEntry]) -> Void)?
    var onLeftArrow: (() -> Void)?
    var onRightArrow: ((FileEntry?) -> Void)?
    var onEscape: (() -> Bool)?
    var onDropFiles: (([URL], URL, DropAction) -> Void)?
    var onToggleVersionStack: ((FileEntry) -> Void)?
    var contextMenuProvider: (([FileEntry]) -> NSMenu)?

    var displayedEntries: [FileEntry] { entries }

    var selectedEntries: [FileEntry] {
        tableView.selectedRowIndexes.compactMap { entries.indices.contains($0) ? entries[$0] : nil }
    }

    var selectedEntry: FileEntry? {
        let all = selectedEntries
        return all.count == 1 ? all.first : nil
    }

    init(directoryPath: String, entries: [FileEntry], selectedPath: String?) {
        self.directoryPath = directoryPath
        self.entries = entries
        super.init(frame: .zero)
        setup(selectedPath: selectedPath)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func focus() { window?.makeFirstResponder(tableView) }
    func hasFocus() -> Bool { window?.firstResponder === tableView }
    func selectAll() {
        guard !entries.isEmpty else { return }
        suppressSelection = true
        tableView.selectAll(nil)
        suppressSelection = false
        onSelectEntries?(selectedEntries)
    }
    func deselectAll() {
        suppressSelection = true
        tableView.deselectAll(nil)
        suppressSelection = false
    }

    var scrollOffset: CGFloat {
        get { scrollView.contentView.bounds.origin.y }
        set {
            let clip = scrollView.contentView
            let proposed = NSRect(origin: NSPoint(x: clip.bounds.origin.x, y: newValue), size: clip.bounds.size)
            clip.scroll(to: clip.constrainBoundsRect(proposed).origin)
            scrollView.reflectScrolledClipView(clip)
        }
    }

    func revealSelection() {
        if let first = tableView.selectedRowIndexes.first { tableView.scrollRowToVisible(first) }
    }

    func selectPaths(_ paths: [String], reveal: Bool = true) {
        let wanted = Set(paths.map(SelectionPatternMatcher.canonicalPathKey))
        let indexes = IndexSet(entries.indices.filter { wanted.contains(SelectionPatternMatcher.canonicalPathKey(entries[$0].path)) })
        suppressSelection = true
        tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        if reveal { revealSelection() }
        suppressSelection = false
    }

    func updateEntries(_ newEntries: [FileEntry], selectedPath: String?) {
        let wasSelected = selectedEntries.contains { $0.path == selectedPath }
        entries = newEntries
        suppressSelection = true
        tableView.reloadData()
        tableView.sizeLastColumnToFit()
        if let selectedPath, let idx = entries.firstIndex(where: { $0.path == selectedPath }) {
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            // An item that was already selected must not pull the scroll position back to it.
            if !wasSelected { tableView.scrollRowToVisible(idx) }
        } else {
            tableView.deselectAll(nil)
        }
        suppressSelection = false
    }

    private func reloadEntriesColumn() {
        if !entries.isEmpty { tableView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<entries.count), columnIndexes: IndexSet(integer: 0)) }
    }
    func setRecentChangeKeys(_ keys: Set<String>) { guard recentChangeKeys != keys else { return }; recentChangeKeys = keys; reloadEntriesColumn() }
    func setBookmarkStates(_ states: [String: BookmarkBadgeState]) { guard bookmarkStates != states else { return }; bookmarkStates = states; reloadEntriesColumn() }
    func setDiffBadges(_ badges: [String: DiffBadge]) { guard diffBadges != badges else { return }; diffBadges = badges; reloadEntriesColumn() }
    func setFoldedVersionCounts(_ counts: [String: Int], expandedPaths: Set<String> = []) {
        guard foldedVersionCounts != counts || expandedVersionPaths != expandedPaths else { return }
        foldedVersionCounts = counts; expandedVersionPaths = expandedPaths; reloadEntriesColumn()
    }

    func selectAndReveal(path: String) -> Bool {
        let key = RecentChangeTracker.canonicalKey(path)
        guard let idx = entries.firstIndex(where: { RecentChangeTracker.canonicalKey($0.path) == key }) else {
            return false
        }
        suppressSelection = true
        tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        tableView.scrollRowToVisible(idx)
        suppressSelection = false
        onSelectEntries?(selectedEntries)
        return true
    }

    func moveSelection(delta: Int) {
        guard !entries.isEmpty else { return }
        let current = tableView.selectedRow
        let next = min(max(0, (current < 0 ? (delta > 0 ? -1 : entries.count) : current) + delta), entries.count - 1)
        suppressSelection = true
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
        suppressSelection = false
        onSelectEntries?(selectedEntries)
    }

    func openSelected() {
        let all = selectedEntries
        if !all.isEmpty { onDoubleClickEntries?(all) }
    }

    func setPreferredWidth(_ width: CGFloat) {
        let clamped = max(Self.minWidth, width)
        guard abs(widthConstraint.constant - clamped) > 0.5 else { return }
        widthConstraint.constant = clamped
        tableView.sizeLastColumnToFit()
    }

    override func layout() {
        super.layout()
        tableView.sizeLastColumnToFit()
    }

    private func setup(selectedPath: String?) {
        translatesAutoresizingMaskIntoConstraints = false
        widthConstraint = widthAnchor.constraint(equalToConstant: Self.minWidth)
        widthConstraint.isActive = true

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.backgroundColor = .clear
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col"))
        col.minWidth = 100
        col.width = 195
        col.resizingMask = .autoresizingMask
        tableView.addTableColumn(col)
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.autoresizingMask = [.width]
        tableView.headerView = nil
        tableView.rowHeight = 26
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.delegate = self
        tableView.dataSource = self
        tableView.target = self
        tableView.doubleAction = #selector(doubleClicked)
        tableView.onActivatePane = { [weak self] in self?.onActivate?() }
        tableView.onKeyAction = { [weak self] event in self?.handleKey(event) ?? false }
        tableView.onEmptyAreaClick = { [weak self] in self?.onSelectEntries?([]) }
        // Selecting a folder opens it and rebuilds the columns, so report the selection only after the drag.
        tableView.onMarqueeBegan = { [weak self] in
            guard let self else { return }
            suppressSelection = true
            selectionBeforeMarquee = tableView.selectedRowIndexes
        }
        tableView.onMarqueeEnded = { [weak self] completed in
            guard let self else { return }
            suppressSelection = false
            if completed, tableView.selectedRowIndexes != selectionBeforeMarquee { onSelectEntries?(selectedEntries) }
        }
        tableView.menuProvider = { [weak self] event in self?.menu(for: event) }
        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        tableView.setDraggingSourceOperationMask([.copy], forLocal: false)
        tableView.draggingDestinationFeedbackStyle = .regular

        scrollView.documentView = tableView
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        tableView.sizeLastColumnToFit()

        if let selectedPath, let idx = entries.firstIndex(where: { $0.path == selectedPath }) {
            suppressSelection = true
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            tableView.scrollRowToVisible(idx)
            suppressSelection = false
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = tableView.convert(event.locationInWindow, from: nil)
        let row = tableView.row(at: point)
        if row >= 0, entries.indices.contains(row) {
            if !tableView.selectedRowIndexes.contains(row) {
                suppressSelection = true
                tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                suppressSelection = false
            }
            return contextMenuProvider?(selectedEntries)
        }
        return contextMenuProvider?([])
    }

    @objc private func doubleClicked() {
        let row = tableView.clickedRow
        guard row >= 0, entries.indices.contains(row) else { return }
        onDoubleClickEntries?([entries[row]])
    }
}
