import Foundation
import Testing
@testable import FmgrCore

struct FileOperationsTests {
    @Test func collisionSafeDestinationNaming() {
        let dir = URL(fileURLWithPath: "/tmp/target", isDirectory: true)
        var existing: Set<String> = [
            "/tmp/target/report.pdf",
            "/tmp/target/report copy.pdf",
            "/tmp/target/folder",
        ]
        let fileResult = FileOperations.uniqueDestinationURL(
            for: "report.pdf",
            in: dir,
            exists: { existing.contains($0.path) }
        )
        #expect(fileResult.lastPathComponent == "report copy 2.pdf")

        let folderResult = FileOperations.uniqueDestinationURL(
            for: "folder",
            in: dir,
            exists: { existing.contains($0.path) }
        )
        #expect(folderResult.lastPathComponent == "folder copy")

        existing.insert("/tmp/target/.env")
        let dotResult = FileOperations.uniqueDestinationURL(
            for: ".env",
            in: dir,
            exists: { existing.contains($0.path) }
        )
        #expect(dotResult.lastPathComponent == ".env copy")
    }

    @Test func validatesFileNames() throws {
        #expect(try FileOperations.validateFileName("notes.txt") == "notes.txt")
        #expect(throws: FileOperationError.self) { try FileOperations.validateFileName("") }
        #expect(throws: FileOperationError.self) { try FileOperations.validateFileName("   ") }
        #expect(throws: FileOperationError.self) { try FileOperations.validateFileName(".") }
        #expect(throws: FileOperationError.self) { try FileOperations.validateFileName("..") }
        #expect(throws: FileOperationError.self) { try FileOperations.validateFileName("a/b") }
    }

    @Test func createsRenamesCopiesMovesAndListsTempDirectory() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-ops-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let engine = LocalFileSystemEngine()
        let srcDir = try engine.createFolder(named: "src", in: root)
        let dstDir = try engine.createFolder(named: "dst", in: root)
        let fileURL = srcDir.appendingPathComponent("hello.txt")
        try Data("hi".utf8).write(to: fileURL)
        try Data("secret".utf8).write(to: srcDir.appendingPathComponent(".hidden"))

        let visible = try engine.contents(of: srcDir, includeHidden: false)
        #expect(visible.map(\.name) == ["hello.txt"])
        let all = try engine.contents(of: srcDir, includeHidden: true)
        #expect(all.count == 2)

        let renamed = try engine.renameItem(at: fileURL, to: "greet.txt")
        #expect(renamed.lastPathComponent == "greet.txt")

        let copy1 = try engine.copyItem(at: renamed, toDirectory: dstDir)
        let copy2 = try engine.copyItem(at: renamed, toDirectory: dstDir)
        #expect(copy1.lastPathComponent == "greet.txt")
        #expect(copy2.lastPathComponent == "greet copy.txt")

        let moved = try engine.moveItem(at: renamed, toDirectory: dstDir)
        #expect(moved.lastPathComponent == "greet copy 2.txt")
        #expect(!engine.itemExists(at: renamed))
    }

    @Test func sortsDirectoriesFirstAndUsesStandardCompare() {
        let entries = [
            FileEntry(url: URL(fileURLWithPath: "/a/file10.txt"), name: "file10.txt", isDirectory: false, size: 20),
            FileEntry(url: URL(fileURLWithPath: "/a/file2.txt"), name: "file2.txt", isDirectory: false, size: 10),
            FileEntry(url: URL(fileURLWithPath: "/a/Zeta"), name: "Zeta", isDirectory: true),
            FileEntry(url: URL(fileURLWithPath: "/a/alpha"), name: "alpha", isDirectory: true),
        ]
        let byName = FileEntry.sort(entries, key: .name, ascending: true)
        #expect(byName.map(\.name) == ["alpha", "Zeta", "file2.txt", "file10.txt"])

        let bySizeDesc = FileEntry.sort(entries, key: .size, ascending: false)
        #expect(bySizeDesc.map(\.name) == ["alpha", "Zeta", "file10.txt", "file2.txt"])
    }

    @Test func trashUsesInjectedEngineWithoutTouchingRealTrash() throws {
        let fake = FakeTrashEngine()
        let url = URL(fileURLWithPath: "/virtual/file.txt")
        try FileOperations.trashItems([url], using: fake)
        #expect(fake.trashed == [url])
    }
}

private final class FakeTrashEngine: FileSystemEngine, @unchecked Sendable {
    var trashed: [URL] = []

    func contents(of directory: URL, includeHidden: Bool) throws -> [FileEntry] { [] }
    func directoryExists(at url: URL) -> Bool { false }
    func itemExists(at url: URL) -> Bool { true }
    func childDirectories(of directory: URL, includeHidden: Bool) throws -> [URL] { [] }
    func createFolder(named name: String, in directory: URL) throws -> URL { directory.appendingPathComponent(name) }
    func renameItem(at url: URL, to newName: String) throws -> URL { url.deletingLastPathComponent().appendingPathComponent(newName) }
    func trashItem(at url: URL) throws -> URL? { trashed.append(url); return nil }
    func copyItem(at source: URL, toDirectory destination: URL) throws -> URL { destination.appendingPathComponent(source.lastPathComponent) }
    func moveItem(at source: URL, toDirectory destination: URL) throws -> URL { destination.appendingPathComponent(source.lastPathComponent) }
}
