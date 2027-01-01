import AppKit
import FmgrCore

extension ColumnViewController {
    func ancestorChain(for path: String) -> [String] {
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

    func activeColumnDisplayedEntries() -> [FileEntry] { columns.last?.displayedEntries ?? [] }
    func activeColumnSelectedEntries() -> [FileEntry] { columns.last?.selectedEntries ?? [] }

    func selectPaths(_ paths: [String]) {
        guard let activeColumn = columns.last else { return }
        activeColumn.selectPaths(paths)
        let selected = activeColumn.selectedEntries
        if selected.count == 1, !selected[0].isTraversableDirectory {
            selectedFile = selected[0]
            if showInlinePreview { attachPreview(for: selected[0]) } else { removePreview() }
        } else {
            selectedFile = nil
            removePreview()
        }
        onSelectionChange?(selected)
    }

    func applyFilter(query: String, preferredSelection: String? = nil) -> (matched: Int, total: Int) {
        activeFilterQuery = query
        guard let activeColumn = columns.last else { return (0, 0) }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sidecarBase = SidecarAndLockFilter.filter(activeColumnAllEntries, foldSidecars: foldSidecars)
        let diffBase = hideIdenticalInCompare
            ? sidecarBase.filter { activeDiffBadges[DirectoryDiff.canonicalKey($0.name)] != .identical }
            : sidecarBase
        let versioned = VersionStackGrouper.fold(diffBase, foldOlderVersions: foldOlderVersions, expandedKeys: expandedVersionKeys)
        let base = versioned.visibleEntries
        activeFoldedVersionCount = versioned.totalFoldedCount
        activeColumn.setDiffBadges(activeDiffBadges)
        activeColumn.setFoldedVersionCounts(versioned.foldedCountByPath, expandedPaths: versioned.expandedPaths)
        let filtered = FolderEntryFilter.filter(base, query: query)
        activeColumnCount = filtered.count; activeColumnTotal = base.count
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
        return (filtered.count, base.count)
    }

    func handleSelection(entries: [FileEntry], inColumnAt idx: Int, isCurrentColumn: Bool) {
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

    func attachPreview(for entry: FileEntry) {
        removePreview()
        let preview: ColumnPreviewView
        if let reusablePreview, reusablePreview.entry == entry {
            preview = reusablePreview
        } else {
            preview = ColumnPreviewView()
            preview.configure(entry: entry)
        }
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

    func removePreview() {
        previewDivider?.removeFromSuperview(); previewDivider = nil
        previewView?.removeFromSuperview(); previewView = nil
        updateTrailingColumnWidth()
    }
}
