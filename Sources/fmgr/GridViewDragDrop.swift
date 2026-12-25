import AppKit
import FmgrCore

extension GridViewController {
    func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool {
        indexPaths.allSatisfy { entries.indices.contains($0.item) }
    }

    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> (any NSPasteboardWriting)? {
        guard entries.indices.contains(indexPath.item) else { return nil }
        return entries[indexPath.item].url as NSURL
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        validateDrop draggingInfo: any NSDraggingInfo,
        proposedIndexPath proposedDropIndexPath: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
        dropOperation proposedDropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>
    ) -> NSDragOperation {
        let indexPath = proposedDropIndexPath.pointee as IndexPath
        let destURL = resolvedDropURL(indexPath: indexPath, dropOperation: proposedDropOperation.pointee)
        guard let proposal = FileDropHandler.validate(info: draggingInfo, destinationURL: destURL) else {
            return []
        }
        return proposal.operation
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        acceptDrop draggingInfo: any NSDraggingInfo,
        indexPath: IndexPath,
        dropOperation: NSCollectionView.DropOperation
    ) -> Bool {
        let destURL = resolvedDropURL(indexPath: indexPath, dropOperation: dropOperation)
        guard let proposal = FileDropHandler.validate(info: draggingInfo, destinationURL: destURL) else {
            return false
        }
        onDropFiles?(proposal.sources, proposal.destination, proposal.action)
        return true
    }

    private func resolvedDropURL(indexPath: IndexPath, dropOperation: NSCollectionView.DropOperation) -> URL {
        if dropOperation == .on,
           indexPath.section == 0,
           entries.indices.contains(indexPath.item),
           entries[indexPath.item].isTraversableDirectory {
            return entries[indexPath.item].url
        }
        return URL(fileURLWithPath: currentDirectoryPath)
    }
}
