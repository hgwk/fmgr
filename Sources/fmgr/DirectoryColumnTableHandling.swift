import AppKit
import FmgrCore

extension DirectoryColumnView {
    private static let cellID = NSUserInterfaceItemIdentifier("columnEntry")

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ClearTableRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard entries.indices.contains(row) else { return nil }
        let cell = (tableView.makeView(withIdentifier: Self.cellID, owner: self) as? ColumnEntryCellView)
            ?? ColumnEntryCellView(identifier: Self.cellID)
        let changeKey = RecentChangeTracker.canonicalKey(entries[row].path)
        let isRecent = recentChangeKeys.contains(changeKey)
        let bmState = entries[row].isTraversableDirectory ? bookmarkStates[changeKey] : nil
        let isLocked = officeLockedKeys.contains(SidecarAndLockFilter.canonicalKey(entries[row].name))
        let badge = diffBadges[DirectoryDiff.canonicalKey(entries[row].name)]
        let entry = entries[row]; let vKey = VersionStackGrouper.canonicalPathKey(entry.path)
        cell.configure(entry: entry, isRecentlyChanged: isRecent, isOfficeLocked: isLocked, bookmarkState: bmState, diffBadge: badge, foldedVersionCount: foldedVersionCounts[vKey] ?? 0, isVersionStackExpanded: expandedVersionPaths.contains(vKey))
        cell.onToggleVersionStack = { [weak self] in self?.onToggleVersionStack?(entry) }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !suppressSelection else { return }
        onSelectEntries?(selectedEntries)
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard entries.indices.contains(row) else { return nil }
        return entries[row].url as NSURL
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: any NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        let target = resolvedDropTarget(row: row, dropOperation: dropOperation)
        guard let proposal = FileDropHandler.validate(info: info, destinationURL: target.url) else { return [] }
        tableView.setDropRow(target.highlightRow, dropOperation: .on)
        return proposal.operation
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: any NSDraggingInfo,
        row: Int,
        dropOperation: NSTableView.DropOperation
    ) -> Bool {
        let target = resolvedDropTarget(row: row, dropOperation: dropOperation)
        guard let proposal = FileDropHandler.validate(info: info, destinationURL: target.url) else { return false }
        onDropFiles?(proposal.sources, proposal.destination, proposal.action)
        return true
    }

    private func resolvedDropTarget(row: Int, dropOperation: NSTableView.DropOperation) -> (url: URL, highlightRow: Int) {
        if dropOperation == .on, row >= 0, entries.indices.contains(row), entries[row].isTraversableDirectory {
            return (entries[row].url, row)
        }
        return (URL(fileURLWithPath: directoryPath), -1)
    }

    func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53: return onEscape?() ?? false
        case 123: onLeftArrow?(); return true
        case 124: onRightArrow?(selectedEntry); return true
        case 36, 76:
            let all = selectedEntries
            if !all.isEmpty { onDoubleClickEntries?(all); return true }
        default: break
        }
        return false
    }
}
