import Foundation
import Testing
@testable import FmgrCore

struct SymlinkDirectoryTests {
    @Test func enumeratesSymlinkedDirectoryPreservingLogicalPaths() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-symlink-\(UUID().uuidString)", isDirectory: true)
        let target = root.appendingPathComponent("real-target", isDirectory: true)
        let sub = target.appendingPathComponent("My Drive", isDirectory: true)
        let file = target.appendingPathComponent("notes.txt")
        let hidden = target.appendingPathComponent(".hidden")
        let link = root.appendingPathComponent("Google Drive")

        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data("ok".utf8).write(to: file)
        try Data("secret".utf8).write(to: hidden)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        defer { try? FileManager.default.removeItem(at: root) }

        let engine = LocalFileSystemEngine()
        let logicalPrefix = DirectoryHistory.normalize(link.path) + "/"

        let visibleEntries = try engine.contents(of: link, includeHidden: false)
        #expect(Set(visibleEntries.map(\.name)) == ["My Drive", "notes.txt"])
        #expect(visibleEntries.allSatisfy { $0.path.hasPrefix(logicalPrefix) })

        let allEntries = try engine.contents(of: link, includeHidden: true)
        #expect(Set(allEntries.map(\.name)) == ["My Drive", "notes.txt", ".hidden"])
        #expect(allEntries.allSatisfy { $0.path.hasPrefix(logicalPrefix) })

        let childDirs = try engine.childDirectories(of: link, includeHidden: false)
        #expect(childDirs.count == 1)
        #expect(DirectoryHistory.normalize(childDirs[0].path) == logicalPrefix + "My Drive")
    }

    @Test func metadataCountsChildrenOfSymlinkedDirectory() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-symlink-meta-\(UUID().uuidString)", isDirectory: true)
        let target = root.appendingPathComponent("real", isDirectory: true)
        let link = root.appendingPathComponent("link-dir")

        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: target.appendingPathComponent("visible1.txt"))
        try FileManager.default.createDirectory(at: target.appendingPathComponent("visible-dir"), withIntermediateDirectories: true)
        try Data("h".utf8).write(to: target.appendingPathComponent(".dotfile"))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        defer { try? FileManager.default.removeItem(at: root) }

        let meta = FileMetadata.load(for: link)
        #expect(meta.isSymlink == true)
        #expect(meta.isDirectory == true)
        #expect(meta.isTraversableDirectory == true)
        #expect(meta.symlinkTarget == target.path)
        #expect(meta.path == DirectoryHistory.normalize(link.path))
        #expect(meta.visibleChildCount == 2)
        #expect(meta.hiddenChildCount == 1)
        #expect(meta.childCount == 3)
    }

    @Test func danglingSymlinkThrowsDirectoryNotFound() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-symlink-dangle-\(UUID().uuidString)", isDirectory: true)
        let missing = root.appendingPathComponent("does-not-exist")
        let dangling = root.appendingPathComponent("broken-link")

        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: missing)
        defer { try? FileManager.default.removeItem(at: root) }

        let engine = LocalFileSystemEngine()
        #expect(!engine.directoryExists(at: dangling))
        #expect(throws: FileOperationError.directoryNotFound(dangling.path)) {
            _ = try engine.contents(of: dangling, includeHidden: false)
        }
        #expect(throws: FileOperationError.directoryNotFound(dangling.path)) {
            _ = try engine.childDirectories(of: dangling, includeHidden: false)
        }
    }
}
