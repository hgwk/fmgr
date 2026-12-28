import AppKit
import FmgrCore

extension ListViewController {
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard let item = entry(atRow: row) else { return nil }
        return item.url as NSURL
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
        if dropOperation == .on, let target = entry(atRow: row), target.isTraversableDirectory {
            return (target.url, row)
        }
        return (URL(fileURLWithPath: currentDirectoryPath), -1)
    }
}
