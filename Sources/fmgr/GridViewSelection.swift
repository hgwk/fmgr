import AppKit
import FmgrCore

extension GridViewController {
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

    func handleKeyDown(_ event: NSEvent) -> Bool {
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

    func buildContextMenu(for event: NSEvent) -> NSMenu? {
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
}
