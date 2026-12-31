import Foundation
import Testing
@testable import FmgrCore

@Suite("Compress and Extract Here")
struct ArchiveServiceTests {
    @Test("compress names the zip after a single item and numbers collisions")
    func compressSingleItems() throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        let file = try box.write("foo.pdf")
        try box.write("assets v1.2/a.txt")
        let first = try ArchiveService.compress(items: [file], in: box.root)
        let second = try ArchiveService.compress(items: [file], in: box.root)
        let folder = try ArchiveService.compress(items: [box.url("assets v1.2")], in: box.root)
        #expect(first.lastPathComponent == "foo.zip")
        #expect(second.lastPathComponent == "foo 2.zip")
        #expect(folder.lastPathComponent == "assets v1.2.zip")
        #expect(try box.entryNames(first) == ["foo.pdf"])
        #expect(try box.entryNames(folder) == ["assets v1.2/", "assets v1.2/a.txt"])
        #expect(try box.names() == ["foo.pdf", "assets v1.2", "foo.zip", "foo 2.zip", "assets v1.2.zip"])
    }

    @Test("compress keeps dash, Korean, and spaced names, and stores links as links")
    func compressSpecialNames() throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        let items = [try box.write("-draft.txt"), try box.write("보고서 1.txt"), box.url("link")]
        try FileManager.default.createSymbolicLink(atPath: items[2].path, withDestinationPath: "missing")
        let zip = try ArchiveService.compress(items: items, in: box.root)
        #expect(zip.lastPathComponent == "Archive.zip")
        let names = try box.entryNames(zip).map(\.precomposedStringWithCanonicalMapping)
        #expect(names == ["-draft.txt", "보고서 1.txt", "link"])
        #expect(try box.bsdtar(["-tvf", zip.path]).contains("link -> missing"))
    }

    @Test("compress fails without leftovers when an item is missing")
    func compressMissingItem() throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        let file = try box.write("a.txt")
        #expect(throws: CocoaError.self) { try ArchiveService.compress(items: [file, box.url("gone")], in: box.root) }
        #expect(try box.names() == ["a.txt"])
    }

    @Test("one undo step moves the result to the Trash, and redo brings it back", arguments: [CreatedItemKind.createZip, .extract])
    func undoMovesResultToTrash(kind: CreatedItemKind) throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        let zip = try ArchiveService.compress(items: [try box.write("note.txt")], in: box.root)
        let made = kind == .createZip ? zip : try ArchiveService.extract(archive: zip, in: box.root)
        let trash = LocalTrash(folder: box.url("trash"))
        try FileManager.default.createDirectory(at: trash.folder, withIntermediateDirectories: true)
        var stack = FileUndoStack()
        stack.push(.create(kind: kind, items: [made]))
        #expect(stack.undoTitle == (kind == .createZip ? "Create Zip" : "Extract"))
        try stack.undo(using: trash)
        #expect(!FileManager.default.fileExists(atPath: made.path))
        #expect(FileManager.default.fileExists(atPath: box.url("note.txt").path))
        #expect(!stack.canUndo)
        try stack.redo(using: trash)
        #expect(FileManager.default.fileExists(atPath: made.path))
    }

    @Test("supported extensions ignore case, and compound ones are stripped whole")
    func recognizesExtensions() {
        for name in ["a.zip", "a.TAR", "a.tar.gz", "a.Tgz", "a.tar.bz2", "a.tbz2", "a.tar.xz", "a.txz"] {
            #expect(ArchiveService.archiveStem(name) == "a")
        }
        for name in ["a.gz", "a.7z", "zip", ".zip", "a.zip.txt"] {
            #expect(!ArchiveService.canExtract(URL(fileURLWithPath: "/tmp/\(name)")))
        }
    }

    @Test("a single top-level item lands directly, numbered when its name is taken")
    func extractSingleRoot() throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        try box.write("bundle/읽기.txt", "안녕")
        let zip = try ArchiveService.compress(items: [box.url("bundle")], in: box.root)
        let copy = try ArchiveService.extract(archive: zip, in: box.root)
        #expect(copy.lastPathComponent == "bundle 2")
        #expect(try box.text("읽기.txt", in: copy) == "안녕")
        let file = try ArchiveService.compress(items: [try box.write("one.txt")], in: box.root)
        #expect(try ArchiveService.extract(archive: file, in: box.root).lastPathComponent == "one 2.txt")
        #expect(try box.names().filter { $0.hasPrefix(".") }.isEmpty)
    }

    @Test("__MACOSX is dropped, even when its metadata is damaged")
    func extractIgnoresMacMetadata() throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        let tar = try box.tar("plain.tar", [.init(name: "app/a.txt"), .init(name: "__MACOSX/app/b.txt")])
        let plain = try ArchiveService.extract(archive: tar, in: box.root)
        #expect(plain.lastPathComponent == "app")
        // An AppleDouble entry with junk inside makes bsdtar fail unless metadata is skipped.
        try box.write("src/__MACOSX/app/holder.txt", "junk")
        try box.write("src/app/a.txt")
        try box.bsdtar(["-c", "--format", "zip", "-s", ",holder.txt,._a.txt,", "-C", "src", "-f", "mac.zip", "app", "__MACOSX"])
        let mac = try ArchiveService.extract(archive: box.url("mac.zip"), in: box.root)
        #expect(mac.lastPathComponent == "app 2")
        #expect(try box.text("a.txt", in: mac) == "data")
    }

    @Test("several top-level items land in a folder named after the archive", arguments: ["bundle.zip", "bundle.tar.gz"])
    func extractMultipleRoots(name: String) throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        try box.write("a.txt"); try box.write("b.txt")
        try box.bsdtar(["-acf", name, "./a.txt", "b.txt"])
        let first = try ArchiveService.extract(archive: box.url(name), in: box.root)
        let second = try ArchiveService.extract(archive: box.url(name), in: box.root)
        #expect(first.lastPathComponent == "bundle")
        #expect(second.lastPathComponent == "bundle 2")
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: second.path)) == ["a.txt", "b.txt"])
    }
}

private struct LocalTrash: FileUndoExecutor {
    let folder: URL

    func itemExists(at url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    func moveExact(from source: URL, to destination: URL) throws {
        try FileManager.default.moveItem(at: source, to: destination)
    }
    func trashItem(at url: URL) throws -> URL? {
        let target = folder.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: target)
        return target
    }
}
