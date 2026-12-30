import Foundation
import Testing
@testable import FmgrCore

@Suite("OriginalItemResolver")
struct OriginalItemResolverTests {
    private let fm = FileManager.default

    /// The body gets a real path, because the temporary folder itself sits behind a symlink.
    private func withTempFolder(_ body: (URL) throws -> Void) throws {
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-original-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let real = try #require(realpath(root.path, nil))
        defer { free(real) }
        try body(URL(fileURLWithPath: String(cString: real)))
    }

    private func makeAlias(at alias: URL, to target: URL) throws {
        let data = try target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
        try URL.writeBookmarkData(data, to: alias)
    }

    @Test("follows relative symlink chains, including through a symlinked folder")
    func symlinks() throws {
        try withTempFolder { root in
            let deep = root.appendingPathComponent("real/deep")
            try fm.createDirectory(at: deep, withIntermediateDirectories: true)
            let file = root.appendingPathComponent("real/a.txt")
            try Data("a".utf8).write(to: file)
            try fm.createSymbolicLink(atPath: deep.appendingPathComponent("up").path, withDestinationPath: "../a.txt")
            try fm.createSymbolicLink(atPath: root.appendingPathComponent("shortcut").path, withDestinationPath: "real/deep")
            let outer = root.appendingPathComponent("outer")
            try fm.createSymbolicLink(atPath: outer.path, withDestinationPath: "shortcut/up")

            #expect(OriginalItemResolver.isLink(outer))
            #expect(!OriginalItemResolver.isLink(file))
            #expect(try OriginalItemResolver.resolve(outer).path == file.path)
            #expect(try OriginalItemResolver.resolve(root.appendingPathComponent("shortcut/up")).path == file.path)
        }
    }

    @Test("resolves a Finder alias even after its original is renamed")
    func finderAlias() throws {
        try withTempFolder { root in
            let file = root.appendingPathComponent("a.txt")
            let renamed = root.appendingPathComponent("b.txt")
            let alias = root.appendingPathComponent("a alias")
            try Data("a".utf8).write(to: file)
            try makeAlias(at: alias, to: file)
            #expect(OriginalItemResolver.isLink(alias))

            try fm.moveItem(at: file, to: renamed)
            let resolved = try OriginalItemResolver.resolve(alias)
            #expect(resolved.lastPathComponent == "b.txt")
        }
    }

    @Test("reports the missing target of broken links and link loops")
    func brokenLinks() throws {
        try withTempFolder { root in
            let broken = root.appendingPathComponent("broken")
            try fm.createSymbolicLink(atPath: broken.path, withDestinationPath: "gone.txt")
            #expect(OriginalItemResolver.isLink(broken))
            #expect(throws: OriginalItemError.notFound("gone.txt")) { try OriginalItemResolver.resolve(broken) }

            let loop = root.appendingPathComponent("loop")
            try fm.createSymbolicLink(atPath: loop.path, withDestinationPath: "loop")
            #expect(throws: OriginalItemError.notFound("loop")) { try OriginalItemResolver.resolve(loop) }

            let file = root.appendingPathComponent("a.txt")
            let alias = root.appendingPathComponent("a alias")
            try Data("a".utf8).write(to: file)
            try makeAlias(at: alias, to: file)
            try fm.removeItem(at: file)
            let error = #expect(throws: OriginalItemError.self) { try OriginalItemResolver.resolve(alias) }
            #expect(error?.localizedDescription.hasSuffix("a.txt") == true)
        }
    }
}
