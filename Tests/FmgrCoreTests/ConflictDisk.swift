import Foundation
@testable import FmgrCore

/// Real temporary folders with a private trash folder, so tests never touch the user's Trash.
struct ConflictDisk: FileSystemEngine, FileUndoExecutor {
    let root: URL
    let dst: URL
    let trash: URL
    let incoming: URL
    let other: URL
    var failsTrash = false
    var local = LocalFileSystemEngine()

    var target: URL { dst.appendingPathComponent("a.txt") }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-replace-\(UUID().uuidString)", isDirectory: true)
        let src = root.appendingPathComponent("src", isDirectory: true)
        dst = root.appendingPathComponent("dst", isDirectory: true)
        trash = root.appendingPathComponent("trash", isDirectory: true)
        incoming = src.appendingPathComponent("a.txt")
        other = src.appendingPathComponent("other.txt")
        for folder in [src, dst, trash] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data("new".utf8).write(to: incoming)
        try Data("other".utf8).write(to: other)
        try Data("old".utf8).write(to: target)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
    func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
    func names(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    func trashItem(at url: URL) throws -> URL? {
        if failsTrash { throw FileOperationError.directoryNotFound("trash") }
        let trashed = trash.appendingPathComponent(UUID().uuidString)
        try FileManager.default.moveItem(at: url, to: trashed)
        return trashed
    }

    func moveExact(from source: URL, to destination: URL) throws {
        try LocalFileUndoExecutor().moveExact(from: source, to: destination)
    }

    func itemExists(at url: URL) -> Bool { local.itemExists(at: url) }
    func directoryExists(at url: URL) -> Bool { local.directoryExists(at: url) }
    func copyItem(at source: URL, toDirectory destination: URL) throws -> URL { try local.copyItem(at: source, toDirectory: destination) }
    func moveItem(at source: URL, toDirectory destination: URL) throws -> URL { try local.moveItem(at: source, toDirectory: destination) }
    func copyItem(at source: URL, toDirectory destination: URL, control: TransferControl) throws -> URL {
        try local.copyItem(at: source, toDirectory: destination, control: control)
    }
    func moveItem(at source: URL, toDirectory destination: URL, control: TransferControl) throws -> URL {
        try local.moveItem(at: source, toDirectory: destination, control: control)
    }
    func contents(of directory: URL, includeHidden: Bool) throws -> [FileEntry] { try local.contents(of: directory, includeHidden: includeHidden) }
    func childDirectories(of directory: URL, includeHidden: Bool) throws -> [URL] { try local.childDirectories(of: directory, includeHidden: includeHidden) }
    func createFolder(named name: String, in directory: URL) throws -> URL { try local.createFolder(named: name, in: directory) }
    func renameItem(at url: URL, to newName: String) throws -> URL { try local.renameItem(at: url, to: newName) }
}
