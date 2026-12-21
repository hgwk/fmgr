import AppKit
import FmgrCore

extension ListViewController {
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
        guard let proposal = FileDropHandler.validate(info: info, destinationURL: target.url) else {
            return []
        }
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
        guard let proposal = FileDropHandler.validate(info: info, destinationURL: target.url) else {
            return false
        }
        onDropFiles?(proposal.sources, proposal.destination, proposal.action)
        return true
    }

    private func resolvedDropTarget(row: Int, dropOperation: NSTableView.DropOperation) -> (url: URL, highlightRow: Int) {
        if dropOperation == .on, row >= 0, entries.indices.contains(row), entries[row].isTraversableDirectory {
            return (entries[row].url, row)
        }
        return (URL(fileURLWithPath: currentDirectoryPath), -1)
    }
}
