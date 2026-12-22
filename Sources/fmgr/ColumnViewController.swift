import AppKit
import FmgrCore

@MainActor
final class ColumnViewController: NSViewController {
    private let scrollView = NSScrollView()
    private let columnsStack = NSStackView()
    private var columns: [DirectoryColumnView] = []
    private var previewView: ColumnPreviewView?
    private var previewDivider: NSView?
    private var currentPath: String = NSHomeDirectory()
    private var selectedFile: FileEntry?
    private(set) var activeColumnAllEntries: [FileEntry] = []
    private var recentChangeKeys: Set<String> = []
    private var activeFilterQuery = ""
    var foldSidecars = false
    private var loadGeneration = 0
    private var sortKey: FileSortKey = .name
    private var sortAscending = true
    private var showHidden = false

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
    var onEscape: (() -> Bool)?
    var contextMenuProvider: (([FileEntry]) -> NSMenu)?
    private(set) var activeColumnCount = 0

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
            doc.heightAnchor.constraint(equalTo: scrollView.heightAnchor),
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

    private func updateTrailingColumnWidth() {
        columns.last?.setPreferredWidth(DirectoryColumnView.minWidth)
    }

    func selectedEntries() -> [FileEntry] {
        if let focused = columns.first(where: { $0.hasFocus() }) {
            let items = focused.selectedEntries
            if !items.isEmpty { return items }
        }
        if let selectedFile { return [selectedFile] }
        return columns.last?.selectedEntries ?? []
    }

    func selectAll() {
        let target = columns.first(where: { $0.hasFocus() }) ?? columns.last
        target?.selectAll()
    }

    func deselectAll() {
        columns.forEach { $0.deselectAll() }
        selectedFile = nil
        removePreview()
    }

    func applyFilter(query: String, preferredSelection: String? = nil) -> (matched: Int, total: Int) {
        activeFilterQuery = query
        guard let activeColumn = columns.last else { return (0, 0) }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = SidecarAndLockFilter.filter(activeColumnAllEntries, foldSidecars: foldSidecars)
        let filtered = FolderEntryFilter.filter(base, query: query)
        let currentSelected = preferredSelection ?? selectedEntries().first?.path
        let targetSelection: String?
        if let currentSelected, filtered.contains(where: { $0.path == currentSelected }) {
            targetSelection = currentSelected
        } else if !trimmed.isEmpty {
            targetSelection = filtered.first?.path
        } else {
            targetSelection = nil
        }
        activeColumn.updateEntries(filtered, selectedPath: targetSelection)
        if let targetSelection, let match = filtered.first(where: { $0.path == targetSelection }), !match.isTraversableDirectory {
            selectedFile = match
            if showInlinePreview { attachPreview(for: match) }
        } else {
            selectedFile = nil
            removePreview()
        }
        return (filtered.count, activeColumnAllEntries.count)
    }

    func moveSelection(delta: Int) { columns.last?.moveSelection(delta: delta) }
    func openSelected() { columns.last?.openSelected() }
    func clearFilterState() { activeFilterQuery = "" }
    func setRecentChangeKeys(_ keys: Set<String>) { recentChangeKeys = keys; columns.last?.setRecentChangeKeys(keys) }
    func selectAndReveal(path: String) -> Bool { columns.last?.selectAndReveal(path: path) ?? false }

    func reload(
        path: String,
        sortKey: FileSortKey,
        ascending: Bool,
        showHidden: Bool,
        selectedPath: String?
    ) {
        self.currentPath = DirectoryHistory.normalize(path)
        self.sortKey = sortKey
        self.sortAscending = ascending
        self.showHidden = showHidden
        loadGeneration += 1
        let generation = loadGeneration

        let chain = ancestorChain(for: currentPath)
        Task.detached(priority: .userInitiated) { [sortKey, ascending, showHidden] in
            let engine = LocalFileSystemEngine()
            var loaded: [(path: String, entries: [FileEntry], highlight: String?, error: String?)] = []
            for (idx, dirPath) in chain.enumerated() {
                let raw: [FileEntry]; let err: String?
                do { raw = try engine.contents(of: URL(fileURLWithPath: dirPath), includeHidden: showHidden); err = nil }
                catch { raw = []; err = error.localizedDescription }
                let sorted = FileEntry.sort(raw, key: sortKey, ascending: ascending)
                loaded.append((dirPath, sorted, idx + 1 < chain.count ? chain[idx + 1] : selectedPath, err))
            }
            await MainActor.run { [weak self] in
                guard let self, self.loadGeneration == generation else { return }
                self.render(loadedColumns: loaded)
            }
        }
    }

    private func ancestorChain(for path: String) -> [String] {
        let home = DirectoryHistory.normalize(NSHomeDirectory())
        var chain: [String] = []
        var cursor = path
        while true {
            chain.insert(cursor, at: 0)
            if cursor == home || chain.count >= 4 {
                break
            }
            guard let parent = DirectoryHistory.parentPath(of: cursor) else { break }
            cursor = parent
        }
        return chain
    }

    private func render(loadedColumns: [(path: String, entries: [FileEntry], highlight: String?, error: String?)]) {
        columnsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        columns = []
        previewView = nil; previewDivider = nil
        selectedFile = nil

        var activeCounts: (Int, Int, String?)?
        for (idx, item) in loadedColumns.enumerated() {
            let isCurrent = idx == loadedColumns.count - 1
            let base = SidecarAndLockFilter.filter(item.entries, foldSidecars: foldSidecars)
            let displayed = isCurrent ? FolderEntryFilter.filter(base, query: activeFilterQuery) : base
            if isCurrent { activeColumnAllEntries = item.entries; activeCounts = (displayed.count, base.count, item.error); activeColumnCount = displayed.count }
            let col = DirectoryColumnView(directoryPath: item.path, entries: displayed, selectedPath: item.highlight)
            col.officeLockedKeys = SidecarAndLockFilter.officeLockedKeys(in: item.entries)
            if isCurrent { col.recentChangeKeys = recentChangeKeys }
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
            col.contextMenuProvider = { [weak self] entries in self?.contextMenuProvider?(entries) ?? NSMenu() }
            columnsStack.addArrangedSubview(col)
            col.heightAnchor.constraint(equalTo: columnsStack.heightAnchor).isActive = true
            columns.append(col)

            if !isCurrent {
                let divider = FmgrTheme.hairlineView(horizontal: false)
                columnsStack.addArrangedSubview(divider)
                divider.heightAnchor.constraint(equalTo: columnsStack.heightAnchor).isActive = true
            }

            if isCurrent, let highlight = item.highlight,
               let match = item.entries.first(where: { $0.path == highlight }),
               !match.isTraversableDirectory {
                selectedFile = match
                if showInlinePreview {
                    attachPreview(for: match)
                }
            }
        }

        if let activeCounts {
            onActiveColumnLoaded?(activeCounts.0, activeCounts.1, activeCounts.2)
        }
        updateTrailingColumnWidth()
        view.layoutSubtreeIfNeeded()
        let maxX = max(0, (scrollView.documentView?.frame.width ?? 0) - scrollView.contentView.bounds.width)
        scrollView.contentView.scroll(to: NSPoint(x: maxX, y: 0))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func handleSelection(entries: [FileEntry], inColumnAt idx: Int, isCurrentColumn: Bool) {
        onActivatePane?()
        if entries.isEmpty {
            if isCurrentColumn { selectedFile = nil; removePreview() }
            onSelectionChange?([])
            return
        }
        if entries.count > 1 {
            selectedFile = nil
            removePreview()
            onSelectionChange?(entries)
            return
        }
        let entry = entries[0]
        if entry.isTraversableDirectory {
            selectedFile = nil
            removePreview()
            onSelectionChange?([entry])
            onNavigate?(entry.path)
        } else if isCurrentColumn {
            selectedFile = entry
            if showInlinePreview { attachPreview(for: entry) } else { removePreview() }
            onSelectionChange?([entry])
        } else {
            onNavigate?(DirectoryHistory.parentPath(of: entry.path) ?? currentPath)
            onSelectionChange?([entry])
        }
    }

    private func attachPreview(for entry: FileEntry) {
        removePreview()
        let preview = ColumnPreviewView()
        preview.configure(entry: entry)
        preview.onOpen = { [weak self] target in self?.onOpenEntries?([target]) }
        preview.onQuickLook = { [weak self] target in self?.onQuickLook?(target) }
        preview.onReveal = { [weak self] target in self?.onReveal?(target) }
        let divider = FmgrTheme.hairlineView(horizontal: false)
        previewDivider = divider; previewView = preview
        columnsStack.addArrangedSubview(divider); columnsStack.addArrangedSubview(preview)
        divider.heightAnchor.constraint(equalTo: columnsStack.heightAnchor).isActive = true
        preview.heightAnchor.constraint(equalTo: columnsStack.heightAnchor).isActive = true
        updateTrailingColumnWidth()
    }

    private func removePreview() {
        previewDivider?.removeFromSuperview(); previewDivider = nil
        previewView?.removeFromSuperview(); previewView = nil
        updateTrailingColumnWidth()
    }
}

private final class ColumnDocView: NSView { override var isFlipped: Bool { true } }
