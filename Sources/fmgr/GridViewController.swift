import AppKit
import FmgrCore

struct GridItemBadges {
    let isRecentlyChanged: Bool
    let isOfficeLocked: Bool
    let bookmarkState: BookmarkBadgeState?
    let foldedVersionCount: Int
    let isVersionStackExpanded: Bool
    let diffBadge: DiffBadge?
}

@MainActor
final class GridViewController: NSViewController, NSCollectionViewDataSource, NSCollectionViewDelegate {
    private let scrollView = NSScrollView()
    let collectionView = GridCollectionView()
    private let emptyStateLabel = NSTextField(labelWithString: "")

    var entries: [FileEntry] = []
    var currentDirectoryPath: String = NSHomeDirectory()
    private var recentChangeKeys: Set<String> = []
    private var officeLockedKeys: Set<String> = []
    private var bookmarkStates: [String: BookmarkBadgeState] = [:]
    private var foldedVersionCounts: [String: Int] = [:]
    private var expandedVersionPaths: Set<String> = []
    private var diffBadges: [String: DiffBadge] = [:]
    private let createdItems = NSHashTable<GridItemView>.weakObjects()
    var isUpdatingSelection = false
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

    func setRecentChangeKeys(_ keys: Set<String>) {
        guard recentChangeKeys != keys else { return }
        recentChangeKeys = keys
        refreshBadgesInPlace()
    }

    func setOfficeLockedKeys(_ keys: Set<String>) {
        guard officeLockedKeys != keys else { return }
        officeLockedKeys = keys
    }

    func setBookmarkStates(_ states: [String: BookmarkBadgeState]) {
        guard bookmarkStates != states else { return }
        bookmarkStates = states
        refreshBadgesInPlace()
    }

    /// Goes through every configured item, because the collection view also keeps items prepared just outside the visible area.
    private func refreshBadgesInPlace() {
        for item in createdItems.allObjects {
            guard let entry = item.currentEntry else { continue }
            item.updateBadges(badges(for: entry))
        }
    }

    private func badges(for entry: FileEntry) -> GridItemBadges {
        let changeKey = RecentChangeTracker.canonicalKey(entry.path)
        let versionKey = VersionStackGrouper.canonicalPathKey(entry.path)
        return GridItemBadges(
            isRecentlyChanged: recentChangeKeys.contains(changeKey),
            isOfficeLocked: officeLockedKeys.contains(SidecarAndLockFilter.canonicalKey(entry.name)),
            bookmarkState: entry.isTraversableDirectory ? bookmarkStates[changeKey] : nil,
            foldedVersionCount: foldedVersionCounts[versionKey] ?? 0,
            isVersionStackExpanded: expandedVersionPaths.contains(versionKey),
            diffBadge: diffBadges[DirectoryDiff.canonicalKey(entry.name)]
        )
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

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        entries.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: GridItemView.identifier, for: indexPath) as! GridItemView
        guard entries.indices.contains(indexPath.item) else { return item }
        let entry = entries[indexPath.item]
        item.configure(entry: entry, badges: badges(for: entry))
        createdItems.add(item)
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
final class GridCollectionView: NSCollectionView {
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
