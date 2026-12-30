import Darwin
import Foundation
import Testing
@testable import FmgrCore

@Suite("Directory listing kind and cloud status")
struct DirectoryListingKindTests {
    @Test("Kinds cached per extension equal what the system reports for each item")
    func kindsMatchSystemDescriptions() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("fmgr-kind-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        for name in ["a.txt", "b.TXT", "c.pdf", "d.zzqq", "plain"] {
            #expect(fm.createFile(atPath: dir.appendingPathComponent(name).path, contents: Data()))
        }
        #expect(fm.createFile(atPath: dir.appendingPathComponent("tool").path, contents: Data(), attributes: [.posixPermissions: 0o755]))
        // These share the "txt" extension with regular files but must not share their cached kind.
        try fm.createDirectory(at: dir.appendingPathComponent("folder.txt"), withIntermediateDirectories: false)
        try fm.createSymbolicLink(at: dir.appendingPathComponent("link.txt"), withDestinationURL: dir.appendingPathComponent("c.pdf"))
        #expect(mkfifo(dir.appendingPathComponent("pipe.txt").path, 0o644) == 0)

        let entries = try LocalFileSystemEngine().contents(of: dir, includeHidden: false)
        #expect(entries.count == 9)
        for entry in entries {
            let url = dir.appendingPathComponent(entry.name)
            let expected = try url.resourceValues(forKeys: [.localizedTypeDescriptionKey]).localizedTypeDescription
            #expect(entry.kind == expected, "\(entry.name)")
            #expect(entry.cloudStatus == .local, "\(entry.name)")
        }
    }
}
