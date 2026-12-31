import Foundation

extension FileSystemEngine {
    /// Engines that cannot stop partway or report bytes process the whole item.
    public func copyItem(at source: URL, toDirectory destination: URL, control: TransferControl) throws -> URL {
        try copyItem(at: source, toDirectory: destination)
    }

    public func moveItem(at source: URL, toDirectory destination: URL, control: TransferControl) throws -> URL {
        try moveItem(at: source, toDirectory: destination)
    }
}

extension LocalFileSystemEngine {
    public func copyItem(at source: URL, toDirectory destination: URL) throws -> URL {
        try copyItem(at: source, toDirectory: destination, control: .none)
    }

    public func moveItem(at source: URL, toDirectory destination: URL) throws -> URL {
        try moveItem(at: source, toDirectory: destination, control: .none)
    }

    public func copyItem(at source: URL, toDirectory destination: URL, control: TransferControl) throws -> URL {
        try validateTransfer(of: source, to: destination)
        let target = uniqueTarget(for: source, in: destination)
        if forcesByteCopy || CopyFileEngine.isCrossVolume(source, directory: destination) {
            try CopyFileEngine.copy(source, to: target, control: control)
        } else {
            try FileManager.default.copyItem(at: source, to: target)
        }
        return target
    }

    public func moveItem(at source: URL, toDirectory destination: URL, control: TransferControl) throws -> URL {
        try validateTransfer(of: source, to: destination)
        let sameParent = DirectoryHistory.normalize(source.deletingLastPathComponent().path)
            == DirectoryHistory.normalize(destination.path)
        if sameParent { return source }
        let target = uniqueTarget(for: source, in: destination)
        if forcesByteCopy || CopyFileEngine.isCrossVolume(source, directory: destination) {
            try CopyFileEngine.move(source, to: target, control: control)
        } else {
            try FileManager.default.moveItem(at: source, to: target)
        }
        return target
    }

    private func validateTransfer(of source: URL, to destination: URL) throws {
        guard itemExists(at: source) else {
            throw FileOperationError.sourceNotFound(source.path)
        }
        guard directoryExists(at: destination) else {
            throw FileOperationError.directoryNotFound(destination.path)
        }
        if FileOperations.isDescendant(destination, of: source) {
            throw FileOperationError.cannotMoveIntoSelf(source.path)
        }
    }

    private func uniqueTarget(for source: URL, in destination: URL) -> URL {
        FileOperations.uniqueDestinationURL(for: source.lastPathComponent, in: destination, exists: itemExists(at:))
    }
}
