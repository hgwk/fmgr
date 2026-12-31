import Foundation
import Testing
@testable import FmgrCore

@Suite("Finder tags")
struct FinderTagsTests {
    private func withFiles(_ names: [String], _ body: (URL, [URL]) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-tags-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let urls = names.map { root.appendingPathComponent($0) }
        for url in urls { try Data().write(to: url) }
        try body(root, urls)
    }

    /// What macOS itself reports, read through a fresh URL so nothing is cached.
    private func systemValues(_ url: URL) throws -> (names: [String], label: Int) {
        let values = try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.tagNamesKey, .labelNumberKey])
        return (values.tagNames ?? [], values.labelNumber ?? 0)
    }

    private func attributeExists(_ name: String, _ url: URL) -> Bool {
        getxattr(url.path, name, nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    private func entry(_ name: String, tags: [FinderTag] = []) -> FileEntry {
        FileEntry(url: URL(fileURLWithPath: "/tmp/demo/\(name)"), name: name, isDirectory: false, tags: tags)
    }

    private let urgent = FinderTag(name: "Urgent", color: .yellow)

    @Test("Tags fmgr writes are the tags macOS reports, and the reverse")
    func systemRoundTrip() throws {
        try withFiles(["a.txt", "b.txt"]) { _, urls in
            try FinderTags.write([urgent, FinderTag(.red)], path: urls[0].path)
            let system = try systemValues(urls[0])
            #expect(system.names == ["Urgent", "Red"])
            #expect(system.label == FinderTagColor.red.rawValue)

            try (urls[1] as NSURL).setResourceValue(["Blue", "Custom"], forKey: .tagNamesKey)
            #expect(FinderTags.read(path: urls[1].path) == [FinderTag(.blue), FinderTag(name: "Custom")])
        }
    }

    @Test("Clearing removes both attributes but keeps other Finder info")
    func clearing() throws {
        try withFiles(["a.txt", "b.txt"]) { _, urls in
            var info = [UInt8](repeating: 0, count: 32)
            info[0] = 0x41
            #expect(setxattr(urls[1].path, "com.apple.FinderInfo", info, 32, 0, 0) == 0)
            for url in urls {
                try FinderTags.write([FinderTag(.green)], path: url.path)
                #expect(attributeExists("com.apple.FinderInfo", url))
                try FinderTags.write([], path: url.path)
                try FinderTags.write([], path: url.path)
                #expect(!attributeExists(FinderTags.attributeName, url))
                #expect(FinderTags.read(path: url.path).isEmpty)
                #expect(try systemValues(url).label == 0)
            }
            #expect(!attributeExists("com.apple.FinderInfo", urls[0]))
            #expect(getxattr(urls[1].path, "com.apple.FinderInfo", &info, 32, 0, 0) == 32)
            #expect(info[0] == 0x41 && info[9] == 0)
        }
    }

    @Test("Changing a color keeps custom tags, their colors, and their order")
    func customTagsSurvive() throws {
        let tags = [urgent, FinderTag(name: "Later")]
        let added = FinderTags.setting(.red, on: true, in: tags)
        #expect(added == tags + [FinderTag(.red)])
        #expect(FinderTags.setting(.red, on: true, in: added) == added)
        #expect(FinderTags.setting(.red, on: false, in: added) == tags)
        // A custom tag that happens to be yellow is not the Yellow tag.
        #expect(FinderTags.setting(.yellow, on: false, in: tags) == tags)
        #expect(FinderTags.state(of: .yellow, in: [tags]) == .off)

        try withFiles(["a.txt"]) { _, urls in
            try FinderTags.write(added, path: urls[0].path)
            #expect(FinderTags.read(path: urls[0].path) == added)
        }
    }

    @Test("Korean default names count as the same color tag")
    func koreanNames() {
        let korean = FinderTag(name: "빨간색")
        #expect(korean.color == .red)
        #expect(FinderTags.setting(.red, on: true, in: [korean]) == [korean])
        #expect(FinderTags.setting(.red, on: false, in: [korean]).isEmpty)
        #expect(FolderEntryFilter.filter([entry("a", tags: [korean])], query: "tag:red").count == 1)
    }

    @Test("Mixed selection: add where missing, then remove when all have it")
    func mixedSelection() throws {
        try withFiles(["a.txt", "b.txt", "c.txt"]) { _, urls in
            try FinderTags.write([FinderTag(.red)], path: urls[0].path)
            let lists = { urls.map { FinderTags.read(path: $0.path) } }
            #expect(FinderTags.state(of: .red, in: lists()) == .mixed)

            let add = FinderTagChange.edit(urls) { FinderTags.setting(.red, on: true, in: $0) }
            #expect(add.error == nil)
            #expect(add.changes.map(\.url) == [urls[1], urls[2]])
            #expect(FinderTags.state(of: .red, in: lists()) == .on)

            let remove = FinderTagChange.edit(urls) { FinderTags.setting(.red, on: false, in: $0) }
            #expect(remove.changes.count == 3)
            #expect(FinderTags.state(of: .red, in: lists()) == .off)
        }
    }

    @Test("A failed item is reported and the others are still changed")
    func partialFailure() throws {
        try withFiles(["a.txt"]) { root, urls in
            let missing = root.appendingPathComponent("missing.txt")
            let result = FinderTagChange.edit([missing] + urls) { _ in [FinderTag(.blue)] }
            #expect(result.error != nil)
            #expect(result.changes.map(\.url) == urls)
        }
    }

    @Test("A link is tagged itself, not its target")
    func symlink() throws {
        try withFiles(["a.txt"]) { root, urls in
            let link = root.appendingPathComponent("link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: urls[0])
            try FinderTags.write([FinderTag(.purple)], path: link.path)
            #expect(FinderTags.read(path: link.path) == [FinderTag(.purple)])
            #expect(FinderTags.read(path: urls[0].path).isEmpty)
        }
    }

    @Test("Undo and redo restore each file's own tags")
    func undoRedo() throws {
        try withFiles(["a.txt", "b.txt", "c.txt"]) { _, urls in
            let before = [[urgent, FinderTag(.red)], [FinderTag(.gray)], []]
            for (url, tags) in zip(urls, before) { try FinderTags.write(tags, path: url.path) }
            let lists = { urls.map { FinderTags.read(path: $0.path) } }

            var stack = FileUndoStack()
            stack.push(.setTags(changes: []))
            #expect(!stack.canUndo)
            stack.push(.setTags(changes: FinderTagChange.edit(urls) { _ in [] }.changes))
            #expect(stack.undoTitle == "Tags")
            #expect(lists() == [[], [], []])
            try stack.undo(using: LocalFileUndoExecutor())
            #expect(lists() == before)
            #expect(stack.redoTitle == "Tags")
            try stack.redo(using: LocalFileUndoExecutor())
            #expect(lists() == [[], [], []])

            // One missing file leaves every tag, and the undo step, as they were.
            try FileManager.default.removeItem(at: urls[1])
            #expect(throws: FileUndoError.sourceMissing("b.txt")) { try stack.undo(using: LocalFileUndoExecutor()) }
            #expect(FinderTags.read(path: urls[0].path).isEmpty)
            #expect(stack.canUndo)
        }
    }

    @Test("In-folder filter: tag name, any tag, and custom tags")
    func folderFilter() {
        let entries = [
            entry("red-notes.txt"), entry("b.txt", tags: [FinderTag(.red)]),
            entry("a.txt", tags: [urgent, FinderTag(.blue)]), entry("c.txt", tags: [FinderTag(name: "Later")]),
        ]
        let names = { FolderEntryFilter.filter(entries, query: $0).map(\.name) }
        #expect(names("tag:red") == ["b.txt"])
        #expect(names(" TAG: RED ") == ["b.txt"])
        #expect(names("tag:") == ["b.txt", "a.txt", "c.txt"])
        #expect(names("tag:urg") == ["a.txt"])
        #expect(names("tag:none").isEmpty)
        #expect(names("red") == ["red-notes.txt"])
    }

    @Test("Subfolder search builds a tag predicate")
    func subtreeSearch() {
        let format = { SubtreeSearchQuery.buildPredicate(options: SubtreeSearchOptions(query: $0))?.predicateFormat }
        #expect(format("tag:red") == "kMDItemUserTags CONTAINS[cd] \"red\"")
        #expect(format("tag:it\"s*") == "kMDItemUserTags CONTAINS[cd] \"it\\\"s*\"")
        #expect(format("tag:") == "kMDItemUserTags LIKE \"*\"")
        #expect(format("tags")?.contains("kMDItemFSName") == true)
    }

    @Test("Loader reads small folders at once and carries known tags for big ones")
    func loader() throws {
        try withFiles(["a.txt", "b.txt"]) { root, urls in
            try FinderTags.write([FinderTag(.red)], path: urls[1].path)
            let listed = FileEntry.sort(try LocalFileSystemEngine().contents(of: root, includeHidden: false), key: .name, ascending: true)
            #expect(listed.allSatisfy { $0.tags.isEmpty })
            let small = FinderTagLoader.loadQuickly(listed, in: root, known: [:])
            #expect(small.isComplete)
            #expect(small.entries.map(\.tagNames) == [[], ["Red"]])

            let filler = (0..<FinderTagLoader.immediateLimit).map { entry("missing-\($0)") }
            let known = [listed[0].path: [FinderTag(.blue)]]
            let big = FinderTagLoader.loadQuickly(listed + filler, in: root, known: known)
            #expect(!big.isComplete)
            #expect(big.entries[0].tagNames == ["Blue"])
            // The stale blue tag goes away and the real red one appears.
            let all = try #require(FinderTagLoader.loadAll(big.entries))
            #expect(FinderTagLoader.knownTags(in: all) == [listed[1].path: [FinderTag(.red)]])
        }
    }

    @Test("Dots: last three colors, hollow for colorless tags only")
    func dots() {
        #expect(FinderTags.dots(for: []).isEmpty)
        #expect(FinderTags.dots(for: [FinderTag(name: "Later")]) == [nil])
        let many = [FinderTag(.red), FinderTag(.blue), FinderTag(name: "Later"), FinderTag(.green), urgent]
        #expect(FinderTags.dots(for: many) == [.blue, .green, .yellow])
    }
}
