import Foundation

public enum FileReplaceError: Error, LocalizedError, Equatable, Sendable {
    case folderConflict(String)
    case trashFailed(name: String, reason: String)
    case placementFailed(name: String, reason: String)
    case needsManualRecovery(incomingPath: String, originalPath: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case let .folderConflict(name):
            return "\"\(name)\" was not replaced because folders cannot be replaced."
        case let .trashFailed(name, reason):
            return "\"\(name)\" was not replaced because the existing file could not be moved to the Trash: \(reason)"
        case let .placementFailed(name, reason):
            return "\"\(name)\" was not replaced: \(reason)"
        case let .needsManualRecovery(incomingPath, originalPath, reason):
            return "Replace stopped partway: \(reason)\nIncoming file: \(incomingPath)\nExisting file: \(originalPath)"
        }
    }
}

/// Exact-path file steps that `FileSystemEngine` does not offer.
public protocol ReplaceStaging: Sendable {
    func copyExact(from source: URL, to destination: URL) throws
    func moveExact(from source: URL, to destination: URL) throws
    func copyExact(from source: URL, to destination: URL, control: TransferControl) throws
    func moveExact(from source: URL, to destination: URL, control: TransferControl) throws
    /// Permanently deletes a staged temporary copy. Never called with a user's own file.
    func removeStagedCopy(at url: URL) throws
}

extension ReplaceStaging {
    public func copyExact(from source: URL, to destination: URL, control: TransferControl) throws {
        try copyExact(from: source, to: destination)
    }

    public func moveExact(from source: URL, to destination: URL, control: TransferControl) throws {
        try moveExact(from: source, to: destination)
    }
}

public struct LocalReplaceStaging: ReplaceStaging {
    /// Lets tests use the cross-volume path inside one temporary folder.
    let forcesByteCopy: Bool

    public init() { forcesByteCopy = false }

    init(forcesByteCopy: Bool) { self.forcesByteCopy = forcesByteCopy }

    public func copyExact(from source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source, to: destination)
    }

    public func moveExact(from source: URL, to destination: URL) throws {
        try CaseOnlyRename.moveItem(at: source, to: destination)
    }

    // The destination is already a temporary name here, so the copy needs no staging of its own.
    public func copyExact(from source: URL, to destination: URL, control: TransferControl) throws {
        guard needsByteCopy(source, to: destination) else { return try copyExact(from: source, to: destination) }
        try CopyFileEngine.copy(source, to: destination, isStaged: false, control: control)
    }

    public func moveExact(from source: URL, to destination: URL, control: TransferControl) throws {
        guard needsByteCopy(source, to: destination) else { return try moveExact(from: source, to: destination) }
        try CopyFileEngine.move(source, to: destination, isStaged: false, control: control)
    }

    private func needsByteCopy(_ source: URL, to destination: URL) -> Bool {
        forcesByteCopy || CopyFileEngine.isCrossVolume(source, directory: destination.deletingLastPathComponent())
    }

    public func removeStagedCopy(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}

/// Replaces one item by staging the incoming file first and moving the existing file to the Trash second.
struct FileReplacer {
    let engine: any FileSystemEngine
    let staging: any ReplaceStaging
    let isMove: Bool

    /// `allowsFolders` is for a merge, which has already checked that both items are links or both are packages.
    func replace(
        _ target: URL,
        with source: URL,
        allowsFolders: Bool = false,
        control: TransferControl = .none
    ) throws -> TransferPlacement {
        let name = target.lastPathComponent
        guard allowsFolders || (!engine.directoryExists(at: target) && !engine.directoryExists(at: source)) else {
            throw FileReplaceError.folderConflict(name)
        }
        // On a case-insensitive volume the existing file may be spelled differently; undo must restore that spelling.
        let diskName = (try? target.resourceValues(forKeys: [.nameKey]))?.name ?? name
        let existing = target.deletingLastPathComponent().appendingPathComponent(diskName)
        let staged = target.deletingLastPathComponent().appendingPathComponent(".fmgr-replace-\(UUID().uuidString)")

        do {
            if isMove {
                try staging.moveExact(from: source, to: staged, control: control)
            } else {
                try staging.copyExact(from: source, to: staged, control: control)
            }
        } catch {
            guard engine.itemExists(at: staged) else { throw error }
            // Without its source, the staged file is the only copy left, so report it instead of deleting it.
            guard !isMove || engine.itemExists(at: source) else {
                throw recoveryError(incoming: staged, original: existing, reason: error)
            }
            try? staging.removeStagedCopy(at: staged)
            throw error
        }

        let trashed: URL?
        do {
            trashed = try engine.trashItem(at: existing)
        } catch {
            try unstage(staged, source: source, existing: existing, reason: error)
            throw FileReplaceError.trashFailed(name: name, reason: error.localizedDescription)
        }

        do {
            try staging.moveExact(from: staged, to: target)
        } catch {
            if let trashed {
                do {
                    try staging.moveExact(from: trashed, to: existing)
                } catch {
                    throw recoveryError(incoming: staged, original: trashed, reason: error)
                }
            }
            try unstage(staged, source: source, existing: existing, reason: error)
            throw FileReplaceError.placementFailed(name: name, reason: error.localizedDescription)
        }
        return TransferPlacement(
            placed: target,
            movedFrom: isMove ? source : nil,
            replaced: trashed.map { FileMoveRecord(from: existing, to: $0) }
        )
    }

    /// Returns a moved file to its source, or deletes the temporary copy.
    private func unstage(_ staged: URL, source: URL, existing: URL, reason: any Error) throws {
        guard isMove else {
            try? staging.removeStagedCopy(at: staged)
            return
        }
        do {
            try staging.moveExact(from: staged, to: source)
        } catch {
            throw recoveryError(incoming: staged, original: existing, reason: reason)
        }
    }

    private func recoveryError(incoming: URL, original: URL, reason: any Error) -> FileReplaceError {
        .needsManualRecovery(
            incomingPath: incoming.path,
            originalPath: original.path,
            reason: reason.localizedDescription
        )
    }
}
