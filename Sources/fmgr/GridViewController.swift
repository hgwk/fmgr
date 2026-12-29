import AppKit
import FmgrCore

@MainActor
final class GridViewController: NSViewController, NSCollectionViewDataSource, NSCollectionViewDelegate {
    private let scrollView = NSScrollView()
    private let collectionView = GridCollectionView()
    private let emptyStateLabel = NSTextField(labelWithString: "")

    var entries: [FileEntry] = []
    var currentDirectoryPath: String = NSHomeDirectory()
    private var recentChangeKeys: Set<String> = []
    private var officeLockedKeys: Set<String> = []
    private var bookmarkStates: [String: BookmarkBadgeState] = [:]
    private var foldedVersionCounts: [String: Int] = [:]
    private var expandedVersionPaths: Set<String> = []
    private var diffBadges: [String: DiffBadge] = [:]
    private var isUpdatingSelection = false
    var selectionContext: SelectionContext?
    var typeSelectBuffer = TypeSelectBuffer()

    var onActivatePane: (() -> Void)?
    var onSelectionChange: (([FileEntry]) -> Void)?
    var onOpenEntries: (([FileEntry]) -> Void)?
    var onDropFiles: (([URL], URL, DropAction) -> Void)?
    var onToggleVersionStack: ((FileEntry) -> Void)?
    var onEscape: (() -> Bool)?
    var contextMenuProvider: (([FileEntry]) -> NSMenu)?

    override func loadView() {
        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 118, height: 126)
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 10
        layout.sectionInset = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)

        collectionView.collectionViewLayout = layout
        collectionView.backgroundColors = [.clear]
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(GridItemView.self, forItemWithIdentifier: GridItemView.identifier)
        collectionView.onActivatePane = { [weak self] in self?.onActivatePane?() }
        collectionView.onKeyAction = { [weak self] event in self?.handleKeyDown(event) ?? false }
        collectionView.menuProvider = { [weak self] event in self?.buildContextMenu(for: event) }
        collectionView.registerForDraggedTypes([.fileURL])
        collectionView.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        collectionView.setDraggingSourceOperationMask([.copy], forLocal: false)

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.backgroundColor = .clear
        scrollView.documentView = collectionView
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        emptyStateLabel.font = .systemFont(ofSize: 13, weight: .medium)
        emptyStateLabel.textColor = .tertiaryLabelColor
        emptyStateLabel.alignment = .center
        emptyStateLabel.isHidden = true
        emptyStateLabel.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(scrollView)
        container.addSubview(emptyStateLabel)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            emptyStateLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            emptyStateLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        view = container
    }

    func focus() {
        view.window?.makeFirstResponder(collectionView)
    }

    func update(entries: [FileEntry], selection: SelectionRestoreMode, emptyMessage: String? = nil) {
        self.entries = entries
        isUpdatingSelection = true
        collectionView.reloadData()
        let wanted = Set(selection.paths)
        let indexes = wanted.isEmpty ? [] : entries.indices.filter { wanted.contains(entries[$0].path) }
        collectionView.selectionIndexPaths = Set(indexes.map { IndexPath(item: $0, section: 0) })
        if selection.isExplicit { revealSelection() }
        isUpdatingSelection = false
        emptyStateLabel.stringValue = emptyMessage ?? "Folder is empty"
        emptyStateLabel.isHidden = !entries.isEmpty
    }

    func revealSelection() {
        guard let first = collectionView.selectionIndexPaths.min() else { return }
        collectionView.scrollToItems(at: [first], scrollPosition: .nearestHorizontalEdge)
    }

    func selectedEntries() -> [FileEntry] {
        collectionView.selectionIndexPaths
            .sorted { $0.item < $1.item }
            .compactMap { entries.indices.contains($0.item) ? entries[$0.item] : nil }
    }

    func selectAll() {
        guard !entries.isEmpty else { return }
        let all = Set((0..<entries.count).map { IndexPath(item: $0, section: 0) })
        collectionView.selectionIndexPaths = all
        onSelectionChange?(selectedEntries())
    }

    func deselectAll() {
        collectionView.selectionIndexPaths = []
    }

    func selectPaths(_ paths: [String]) {
        let wanted = Set(paths.map(SelectionPatternMatcher.canonicalPathKey))
        let indexPaths = Set(entries.indices.compactMap { idx -> IndexPath? in
            wanted.contains(SelectionPatternMatcher.canonicalPathKey(entries[idx].path)) ? IndexPath(item: idx, section: 0) : nil
        })
        isUpdatingSelection = true
        collectionView.selectionIndexPaths = indexPaths
        isUpdatingSelection = false
        if let first = indexPaths.min(by: { $0.item < $1.item }) {
            collectionView.scrollToItems(at: [first], scrollPosition: .centeredVertically)
        }
        onSelectionChange?(selectedEntries())
    }

    func setRecentChangeKeys(_ keys: Set<String>) {
        guard recentChangeKeys != keys else { return }
        recentChangeKeys = keys
        collectionView.reloadData()
    }

    func setOfficeLockedKeys(_ keys: Set<String>) {
        guard officeLockedKeys != keys else { return }
        officeLockedKeys = keys
    }

    func setBookmarkStates(_ states: [String: BookmarkBadgeState]) {
        guard bookmarkStates != states else { return }
        bookmarkStates = states
        collectionView.reloadData()
    }

    func setFoldedVersionCounts(_ counts: [String: Int], expandedPaths: Set<String> = []) {
        guard foldedVersionCounts != counts || expandedVersionPaths != expandedPaths else { return }
        foldedVersionCounts = counts
        expandedVersionPaths = expandedPaths
    }

    func setDiffBadges(_ badges: [String: DiffBadge]) {
        guard diffBadges != badges else { return }
        diffBadges = badges
    }

    @discardableResult
    func selectAndReveal(path: String) -> Bool {
        guard let idx = entries.firstIndex(where: { $0.path == path }) else { return false }
        let indexPath = IndexPath(item: idx, section: 0)
        isUpdatingSelection = true
        collectionView.selectionIndexPaths = [indexPath]
        isUpdatingSelection = false
        collectionView.scrollToItems(at: [indexPath], scrollPosition: .centeredVertically)
        return true
    }

    func moveSelection(delta: Int) {
        guard !entries.isEmpty else { return }
        let current = collectionView.selectionIndexPaths.map(\.item).sorted().first
        let next: Int
        if let current {
            next = min(max(0, current + delta), entries.count - 1)
        } else {
            next = delta >= 0 ? 0 : entries.count - 1
        }
        selectItem(at: next)
    }

    func selectItem(at index: Int) {
        let ip = IndexPath(item: index, section: 0)
        collectionView.selectionIndexPaths = [ip]
        collectionView.scrollToItems(at: [ip], scrollPosition: .nearestHorizontalEdge)
        onSelectionChange?(selectedEntries())
    }

    func openSelected() {
        let selected = selectedEntries()
        guard !selected.isEmpty else { return }
        onOpenEntries?(selected)
    }

    private func estimatedColumnCount() -> Int {
        let available = max(118, collectionView.bounds.width - 28)
        return max(1, Int((available + 10) / 128))
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 36, 76:
            openSelected(); return true
        case 53:
            return onEscape?() ?? false
        case 123:
            moveSelection(delta: -1); return true
        case 124:
            moveSelection(delta: 1); return true
        case 125:
            moveSelection(delta: estimatedColumnCount()); return true
        case 126:
            moveSelection(delta: -estimatedColumnCount()); return true
        default:
            return handleTypeSelect(event)
        }
    }

    private func buildContextMenu(for event: NSEvent) -> NSMenu? {
        let point = collectionView.convert(event.locationInWindow, from: nil)
        if let indexPath = collectionView.indexPathForItem(at: point), entries.indices.contains(indexPath.item) {
            if !collectionView.selectionIndexPaths.contains(indexPath) {
                collectionView.selectionIndexPaths = [indexPath]
                onSelectionChange?(selectedEntries())
            }
            return contextMenuProvider?(selectedEntries())
        }
        return contextMenuProvider?([])
    }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        entries.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: GridItemView.identifier, for: indexPath) as! GridItemView
        guard entries.indices.contains(indexPath.item) else { return item }
        let entry = entries[indexPath.item]
        let changeKey = RecentChangeTracker.canonicalKey(entry.path)
        let lockKey = SidecarAndLockFilter.canonicalKey(entry.name)
        let versionKey = VersionStackGrouper.canonicalPathKey(entry.path)
        let folded = foldedVersionCounts[versionKey] ?? 0
        let isExpanded = expandedVersionPaths.contains(versionKey)
        let diff = diffBadges[DirectoryDiff.canonicalKey(entry.name)]
        item.configure(
            entry: entry,
            isRecentlyChanged: recentChangeKeys.contains(changeKey),
            isOfficeLocked: officeLockedKeys.contains(lockKey),
            bookmarkState: entry.isTraversableDirectory ? bookmarkStates[changeKey] : nil,
            foldedVersionCount: folded,
            isVersionStackExpanded: isExpanded,
            diffBadge: diff
        )
        item.onDoubleClick = { [weak self] in
            self?.onOpenEntries?([entry])
        }
        item.onToggleVersionStack = { [weak self] in
            self?.onToggleVersionStack?(entry)
        }
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        guard !isUpdatingSelection else { return }
        onSelectionChange?(selectedEntries())
    }

    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        guard !isUpdatingSelection else { return }
        onSelectionChange?(selectedEntries())
    }
}

@MainActor
private final class GridCollectionView: NSCollectionView {
    var onActivatePane: (() -> Void)?
    var onKeyAction: ((NSEvent) -> Bool)?
    var menuProvider: ((NSEvent) -> NSMenu?)?

    override func mouseDown(with event: NSEvent) {
        onActivatePane?()
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if onKeyAction?(event) == true { return }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onActivatePane?()
        return menuProvider?(event)
    }
}
