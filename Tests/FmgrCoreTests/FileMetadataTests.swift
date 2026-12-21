import Foundation
import Testing
@testable import FmgrCore

struct FileMetadataTests {
    @Test func formatsPOSIXPermissions() {
        #expect(FileMetadata.formatPOSIXPermissions(0o755) == "rwxr-xr-x (755)")
        #expect(FileMetadata.formatPOSIXPermissions(0o644) == "rw-r--r-- (644)")
        #expect(FileMetadata.formatPOSIXPermissions(0o600) == "rw------- (600)")
        #expect(FileMetadata.formatPOSIXPermissions(0o007) == "------rwx (007)")
    }

    @Test func loadsFileDirectoryAndSymlinkMetadata() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-meta-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let fileURL = root.appendingPathComponent("hello.txt")
        try Data("hello world".utf8).write(to: fileURL)
        let linkURL = root.appendingPathComponent("hello-link")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: fileURL)
        let hiddenURL = root.appendingPathComponent(".secret")
        try Data("hidden".utf8).write(to: hiddenURL)

        let fileMeta = FileMetadata.load(for: fileURL)
        #expect(fileMeta.name == "hello.txt")
        #expect(!fileMeta.isTraversableDirectory)
        #expect(fileMeta.sizeBytes == 11)
        #expect(fileMeta.childCount == nil)
        #expect(fileMeta.visibleChildCount == nil)
        #expect(fileMeta.hiddenChildCount == nil)
        #expect(fileMeta.posixPermissions != nil)

        let dirMeta = FileMetadata.load(for: root)
        #expect(dirMeta.isTraversableDirectory)
        #expect(dirMeta.sizeBytes == nil)
        #expect(dirMeta.visibleChildCount == 2)
        #expect(dirMeta.hiddenChildCount == 1)
        #expect(dirMeta.childCount == 3)

        let linkMeta = FileMetadata.load(for: linkURL)
        #expect(linkMeta.isSymlink)
        #expect(linkMeta.symlinkTarget == fileURL.path)
    }
}
