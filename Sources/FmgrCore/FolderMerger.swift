import Darwin
import Foundation

/// What an item is on disk. Links count as themselves, whatever they point to.
enum TransferItemKind {
    case folder
    /// A folder shown as one file, such as an app. Mixing two of them would break both.
    case package
    case other

    init?(of url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        guard info.st_mode & S_IFMT == S_IFDIR else { self = .other; return }
        let isPackage = (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
        self = isPackage ? .package : .folder
    }
}

enum FolderMergeError: Error, LocalizedError, Equatable {
    case nested(String)
    case kindMismatch(String)
    case notEmptied(String)
    case emptiedFolderKept(name: String, reason: String)

    var errorDescription: String? {
        switch self {
        case let .nested(name): return "\"\(name)\" was not merged because one folder is inside the other."
        case let .kindMismatch(name): return "\"\(name)\" was skipped because one item is a folder and the other is not."
        case let .notEmptied(name): return "\"\(name)\" was merged, but the original folder was kept because it is not empty."
        case let .emptiedFolderKept(name, reason):
            return "\"\(name)\" was merged, but the empty original folder could not be moved to the Trash: \(reason)"
        }
    }
}

/// Merges one folder into an existing one, continuing past items that fail. Links are never followed.
/// Items only in the source are placed whole, same-named files are replaced through the Trash, and the rest stays.
final class FolderMerger {
    struct Result {
        var placements: [TransferPlacement] = []
        var failures: [TransferFailure] = []
        var isComplete = false
        var wasCancelled = false
    }

    private let replacer: FileReplacer
    private let control: TransferControl
    private let onItem: (String) -> Void
    private var result = Result()
    private var isCaseSensitive = false
    private var engine: any FileSystemEngine { replacer.engine }
    private var isMove: Bool { replacer.isMove }

    init(replacer: FileReplacer, control: TransferControl, onItem: @escaping (String) -> Void) {
        self.replacer = replacer
        self.control = control
        self.onItem = onItem
    }

    static func canMerge(_ source: URL, into target: URL) -> Bool {
        TransferItemKind(of: source) == .folder && TransferItemKind(of: target) == .folder
            && !isInside(source, target) && !isInside(target, source)
    }

    func merge(_ source: URL, into target: URL) throws -> Result {
        guard Self.canMerge(source, into: target) else { throw FolderMergeError.nested(source.lastPathComponent) }
        if isMove, CopyFileEngine.isCrossVolume(source, directory: source.deletingLastPathComponent()) {
            throw CopyFileError.volumeRoot(name: source.lastPathComponent)
        }
        let values = try? target.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        isCaseSensitive = values?.volumeSupportsCaseSensitiveNames ?? false
        result.isComplete = mergeContents(of: source, into: target) && (!isMove || trashEmptied(source))
        return result
    }

    /// Returns true when every item was merged. A moved folder then holds only empty folders.
    private func mergeContents(of source: URL, into target: URL) -> Bool {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: source.path).sorted()
        } catch {
            fail(source, error)
            return false
        }
        var placedKeys = Set<String>()
        var emptied: [URL] = []
        var isComplete = true
        for name in names {
            if control.isCancelled() { result.wasCancelled = true }
            if result.wasCancelled { isComplete = false; break }
            let (item, existing) = (source.appendingPathComponent(name), target.appendingPathComponent(name))
            onItem(name)
            // The source volume may tell apart names that the destination cannot; those are all kept.
            let isNew = placedKeys.insert(TransferConflictPlanner.nameKey(name, isCaseSensitive: isCaseSensitive)).inserted
            let existingKind = isNew ? TransferItemKind(of: existing) : nil
            if existingKind == .folder, TransferItemKind(of: item) == .folder {
                if mergeContents(of: item, into: existing) { emptied.append(item) } else { isComplete = false }
                continue
            }
            do {
                try place(item, in: target, over: existingKind == nil ? nil : existing)
            } catch CopyFileError.cancelled {
                result.wasCancelled = true
                isComplete = false
            } catch {
                fail(item, error)
                isComplete = false
            }
        }
        // A finished folder goes to the Trash with its parent, or alone when the parent has to stay.
        if isMove, !isComplete { emptied.forEach { _ = trashEmptied($0) } }
        return isComplete
    }

    private func place(_ item: URL, in folder: URL, over existing: URL?) throws {
        var replaced: FileMoveRecord?
        let placed: URL
        if let existing {
            guard TransferItemKind(of: item) == TransferItemKind(of: existing) else {
                throw FolderMergeError.kindMismatch(item.lastPathComponent)
            }
            let placement = try replacer.replace(existing, with: item, allowsFolders: true, control: control)
            (placed, replaced) = (placement.placed, placement.replaced)
        } else if isMove {
            placed = try engine.moveItem(at: item, toDirectory: folder, control: control)
        } else {
            placed = try engine.copyItem(at: item, toDirectory: folder, control: control)
        }
        result.placements.append(TransferPlacement(
            placed: placed, movedFrom: isMove ? item : nil, replaced: replaced, role: .mergedItem
        ))
    }

    /// Uses the Trash, so undo brings the folder back with its tags, permissions, and empty subfolders.
    private func trashEmptied(_ folder: URL) -> Bool {
        let name = folder.lastPathComponent
        guard Self.holdsOnlyFolders(folder) else {
            fail(folder, FolderMergeError.notEmptied(name))
            return false
        }
        do {
            if let trashed = try engine.trashItem(at: folder) {
                result.placements.append(TransferPlacement(placed: trashed, movedFrom: folder, role: .emptiedFolder))
            }
            return true
        } catch {
            fail(folder, FolderMergeError.emptiedFolderKept(name: name, reason: error.localizedDescription))
            return false
        }
    }

    private func fail(_ url: URL, _ error: any Error) {
        result.failures.append(TransferFailure(url: url, message: error.localizedDescription))
    }

    /// False when anything but folders is inside, or when part of it cannot be read.
    static func holdsOnlyFolders(_ folder: URL) -> Bool {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return false }
        return names.allSatisfy { name in
            let item = folder.appendingPathComponent(name)
            var info = stat()
            return lstat(item.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR && holdsOnlyFolders(item)
        }
    }

    /// Compares folder identity at every level, so links and letter case cannot hide the nesting. Also true for the same folder.
    private static func isInside(_ item: URL, _ folder: URL) -> Bool {
        var wanted = stat()
        guard stat(folder.path, &wanted) == 0 else { return false }
        var current = item.resolvingSymlinksInPath()
        while true {
            var info = stat()
            if stat(current.path, &info) == 0, info.st_dev == wanted.st_dev, info.st_ino == wanted.st_ino { return true }
            guard current.path != "/" else { return false }
            current = current.deletingLastPathComponent()
        }
    }
}
