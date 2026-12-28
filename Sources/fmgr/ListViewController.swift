import AppKit
import FmgrCore

@MainActor
final class ListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private static let nameColID = NSUserInterfaceItemIdentifier("name")
    private static let dateColID = NSUserInterfaceItemIdentifier("modifiedDate")
    private static let sizeColID = NSUserInterfaceItemIdentifier("size")
    private static let kindColID = NSUserInterfaceItemIdentifier("kind")

    private let scrollView = HorizontalWheelScrollView()
    private let tableView = FileTableView()
    private let emptyStateLabel = NSTextField(labelWithString: "")
    var entries: [FileEntry] = []
    var rows: [ListRowItem] = []
    var isGroupedByDate = false
    var currentDirectoryPath: String = NSHomeDirectory()
    private var recentChangeKeys: Set<String> = []; private var officeLockedKeys: Set<String> = []; private var bookmarkStates: [String: BookmarkBadgeState] = [:]
    private var diffBadges: [String: DiffBadge] = [:]
    private var foldedVersionCounts: [String: Int] = [:]; private var expandedVersionPaths: Set<String> = []
    private var isUpdatingSelection = false

    private let dateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        return fmt
    }()

    private let sizeFormatter: ByteCountFormatter = {
        let fmt = ByteCountFormatter(); fmt.countStyle = .file; return fmt
    }()

    var onActivatePane: (() -> Void)?
    var onSelectionChange: (([FileEntry]) -> Void)?
    var onOpenEntries: (([FileEntry]) -> Void)?
    var onSortChange: ((FileSortKey, Bool) -> Void)?
    var onDropFiles: (([URL], URL, DropAction) -> Void)?
    var onToggleVersionStack: ((FileEntry) -> Void)?
    var onEscape: (() -> Bool)?
    var contextMenuProvider: (([FileEntry]) -> NSMenu)?

    override func loadView() {
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.backgroundColor = .clear
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 6, right: 0)

        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.rowHeight = 26
        tableView.floatsGroupRows = false
        tableView.intercellSpacing = NSSize(width: 10, height: 2)
        tableView.headerView = ListColumnHeaderView(frame: NSRect(x: 0, y: 0, width: 600, height: ListColumnHeaderView.height))
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.delegate = self
        tableView.dataSource = self
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked)
        tableView.onActivatePane = { [weak self] in self?.onActivatePane?() }
        tableView.onKeyAction = { [weak self] event in self?.handleKeyDown(event) ?? false }
        tableView.onEmptyAreaClick = { [weak self] in self?.onSelectionChange?([]) }
        tableView.menuProvider = { [weak self] event in self?.buildContextMenu(for: event) }
        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        tableView.setDraggingSourceOperationMask([.copy], forLocal: false)
        tableView.draggingDestinationFeedbackStyle = .regular

        addColumn(id: Self.nameColID, title: "Name", width: 320, minWidth: 160, sortKey: "name")
        addColumn(id: Self.dateColID, title: "Date Modified", width: 140, minWidth: 126, sortKey: "modifiedDate")
        addColumn(id: Self.sizeColID, title: "Size", width: 88, minWidth: 68, sortKey: "size")
        addColumn(id: Self.kindColID, title: "Kind", width: 140, minWidth: 90, sortKey: "kind")

        scrollView.documentView = tableView
        emptyStateLabel.font = .systemFont(ofSize: 13, weight: .medium)
        emptyStateLabel.textColor = .tertiaryLabelColor
        emptyStateLabel.alignment = .center
        emptyStateLabel.isHidden = true
        emptyStateLabel.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(scrollView)
        container.addSubview(emptyStateLabel)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            emptyStateLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            emptyStateLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        view = container
    }

    func focus() { view.window?.makeFirstResponder(tableView) }

    func selectAll() {
        let indexes = entryRowIndexes()
        guard !indexes.isEmpty else { return }
        tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        onSelectionChange?(selectedEntries())
    }

    func deselectAll() {
        tableView.deselectAll(nil)
    }

    func update(entries: [FileEntry], sortKey: FileSortKey, ascending: Bool, selectedPath: String?, emptyMessage: String = "Empty folder") {
        self.entries = entries
        self.rows = isGroupedByDate
            ? DateGrouping.buildRows(entries: entries, ascendingDates: sortKey == .modifiedDate && ascending)
            : entries.map(ListRowItem.entry)
        isUpdatingSelection = true
        tableView.sortDescriptors = [NSSortDescriptor(key: sortKey.rawValue, ascending: ascending)]
        tableView.headerView?.needsDisplay = true
        tableView.reloadData()
        if let selectedPath, let idx = rowIndex(forEntryWhere: { $0.path == selectedPath }) {
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            tableView.scrollRowToVisible(idx)
        } else {
            tableView.deselectAll(nil)
            if !rows.isEmpty { tableView.scrollRowToVisible(0) }
        }
        emptyStateLabel.stringValue = emptyMessage
        emptyStateLabel.isHidden = !entries.isEmpty
        isUpdatingSelection = false
    }

    private func reloadNameColumn() {
        let indexes = entryRowIndexes()
        if !indexes.isEmpty { tableView.reloadData(forRowIndexes: indexes, columnIndexes: IndexSet(integer: 0)) }
    }
    func setRecentChangeKeys(_ keys: Set<String>) { guard recentChangeKeys != keys else { return }; recentChangeKeys = keys; reloadNameColumn() }
    func setOfficeLockedKeys(_ keys: Set<String>) { guard officeLockedKeys != keys else { return }; officeLockedKeys = keys; reloadNameColumn() }
    func setBookmarkStates(_ states: [String: BookmarkBadgeState]) { guard bookmarkStates != states else { return }; bookmarkStates = states; reloadNameColumn() }
    func setDiffBadges(_ badges: [String: DiffBadge]) { guard diffBadges != badges else { return }; diffBadges = badges; reloadNameColumn() }
    func setFoldedVersionCounts(_ counts: [String: Int], expandedPaths: Set<String> = []) {
        guard foldedVersionCounts != counts || expandedVersionPaths != expandedPaths else { return }
        foldedVersionCounts = counts; expandedVersionPaths = expandedPaths; reloadNameColumn()
    }

    func selectAndReveal(path: String) -> Bool {
        let targetKey = RecentChangeTracker.canonicalKey(path)
        guard let idx = rowIndex(forEntryWhere: { RecentChangeTracker.canonicalKey($0.path) == targetKey }) else { return false }
        tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        tableView.scrollRowToVisible(idx)
        return true
    }

    func moveSelection(delta: Int) {
        guard let next = nextSelectableRow(from: tableView.selectedRow, delta: delta) else { return }
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    func openSelected() {
        let selected = selectedEntries()
        if !selected.isEmpty { onOpenEntries?(selected) }
    }

    func selectedEntries() -> [FileEntry] {
        tableView.selectedRowIndexes.compactMap { entry(atRow: $0) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { isHeaderRow(row) }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { !isHeaderRow(row) }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { isHeaderRow(row) ? ListGroupHeaderCellView.rowHeight : 26 }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        isHeaderRow(row) ? ListGroupRowView() : ClearTableRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        if case let .header(_, title, count) = rows[row] {
            let cell = (tableView.makeView(withIdentifier: ListGroupHeaderCellView.identifier, owner: self) as? ListGroupHeaderCellView)
                ?? ListGroupHeaderCellView()
            cell.configure(title: title, count: count)
            return cell
        }
        guard let colID = tableColumn?.identifier, let entry = rows[row].entry else { return nil }
        if colID == Self.nameColID {
            let cell = (tableView.makeView(withIdentifier: colID, owner: self) as? NameCellView)
                ?? NameCellView(identifier: colID)
            let changeKey = RecentChangeTracker.canonicalKey(entry.path)
            let isRecent = recentChangeKeys.contains(changeKey)
            let bmState = entry.isTraversableDirectory ? bookmarkStates[changeKey] : nil
            let isLocked = officeLockedKeys.contains(SidecarAndLockFilter.canonicalKey(entry.name))
            let badge = diffBadges[DirectoryDiff.canonicalKey(entry.name)]
            let vKey = VersionStackGrouper.canonicalPathKey(entry.path)
            cell.configure(entry: entry, isRecentlyChanged: isRecent, isOfficeLocked: isLocked, bookmarkState: bmState, diffBadge: badge, foldedVersionCount: foldedVersionCounts[vKey] ?? 0, isVersionStackExpanded: expandedVersionPaths.contains(vKey))
            cell.onToggleVersionStack = { [weak self] in self?.onToggleVersionStack?(entry) }
            return cell
        }
        let cell = (tableView.makeView(withIdentifier: colID, owner: self) as? NSTableCellView)
            ?? makeTextCell(identifier: colID, alignRight: colID == Self.sizeColID)
        switch colID {
        case Self.dateColID:
            cell.textField?.stringValue = entry.modifiedAt.map { dateFormatter.string(from: $0) } ?? "—"
        case Self.sizeColID:
            cell.textField?.stringValue = entry.size.map { sizeFormatter.string(fromByteCount: $0) } ?? "—"
        case Self.kindColID:
            cell.textField?.stringValue = entry.kind
        default:
            cell.textField?.stringValue = ""
        }
        cell.textField?.textColor = entry.isHidden ? .tertiaryLabelColor : .secondaryLabelColor
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdatingSelection else { return }
        onSelectionChange?(selectedEntries())
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard !isUpdatingSelection,
              let descriptor = tableView.sortDescriptors.first,
              let key = descriptor.key.flatMap(FileSortKey.init(rawValue:)) else { return }
        tableView.headerView?.needsDisplay = true
        onSortChange?(key, descriptor.ascending)
    }

    private func buildContextMenu(for event: NSEvent) -> NSMenu? {
        let point = tableView.convert(event.locationInWindow, from: nil)
        let row = tableView.row(at: point)
        let targets: [FileEntry]
        if row >= 0, entry(atRow: row) != nil {
            if !tableView.selectedRowIndexes.contains(row) {
                tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
            targets = selectedEntries()
        } else {
            tableView.deselectAll(nil)
            targets = []
        }
        return contextMenuProvider?(targets)
    }

    private func addColumn(id: NSUserInterfaceItemIdentifier, title: String, width: CGFloat, minWidth: CGFloat, sortKey: String) {
        let col = NSTableColumn(identifier: id)
        col.title = title
        col.width = width
        col.minWidth = minWidth
        col.sortDescriptorPrototype = NSSortDescriptor(key: sortKey, ascending: true)
        if id == Self.sizeColID { col.headerCell.alignment = .right }
        tableView.addTableColumn(col)
    }

    private func makeTextCell(identifier: NSUserInterfaceItemIdentifier, alignRight: Bool) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = identifier
        let field = NSTextField(labelWithString: "")
        field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        field.lineBreakMode = .byTruncatingTail
        field.alignment = alignRight ? .right : .left
        field.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(field)
        cell.textField = field
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            return onEscape?() ?? false
        }
        if event.keyCode == 36 || event.keyCode == 76 {
            let selected = selectedEntries()
            if !selected.isEmpty {
                onOpenEntries?(selected)
                return true
            }
        }
        return false
    }

    @objc private func rowDoubleClicked() {
        guard let item = entry(atRow: tableView.clickedRow) else { return }
        onOpenEntries?([item])
    }
}
