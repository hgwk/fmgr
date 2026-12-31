import Darwin
import Foundation

/// A temporary folder plus hand-built archives, because normal tools refuse to write unsafe entries.
struct ArchiveFixture {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-archive-\(UUID().uuidString)", isDirectory: true).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }

    func url(_ name: String) -> URL { root.appendingPathComponent(name) }

    @discardableResult
    func write(_ name: String, _ text: String = "data") throws -> URL {
        let file = url(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return file
    }

    func text(_ path: String, in folder: URL) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
    }

    func names() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: root.path))
    }

    struct Entry {
        var name: String
        var type: Character = "0"
        var link = ""
        var body = "data"
        var mode = 0o644
        var owner = "user"
        var declaredSize: Int64?
    }

    func tar(_ name: String, _ entries: [Entry]) throws -> URL {
        var archive = Data()
        for entry in entries {
            let body = entry.type == "0" ? Data(entry.body.utf8) : Data()
            var header = [UInt8](repeating: 0, count: 512)
            func put(_ text: String, at offset: Int) {
                for (index, byte) in text.utf8.enumerated() { header[offset + index] = byte }
            }
            func octal(_ value: Int64, width: Int) -> String {
                let digits = String(value, radix: 8)
                return String(repeating: "0", count: width - digits.count) + digits
            }
            put(entry.name, at: 0)
            put(octal(Int64(entry.mode), width: 7), at: 100)
            put(octal(0, width: 7), at: 108)
            put(octal(0, width: 7), at: 116)
            put(octal(entry.declaredSize ?? Int64(body.count), width: 11), at: 124)
            put(octal(0, width: 11), at: 136)
            put("        ", at: 148)
            put(String(entry.type), at: 156)
            put(entry.link, at: 157)
            put("ustar\u{0}00", at: 257)
            put(entry.owner, at: 265)
            put(octal(header.reduce(0) { $0 + Int64($1) }, width: 6) + "\u{0}", at: 148)
            archive.append(contentsOf: header)
            archive.append(body)
            archive.append(Data(count: (512 - body.count % 512) % 512))
        }
        archive.append(Data(count: 1024))
        try archive.write(to: url(name))
        return url(name)
    }

    /// Runs bsdtar in the fixture folder and returns its standard output.
    @discardableResult
    func bsdtar(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        process.currentDirectoryURL = root
        process.arguments = arguments
        process.environment = ["LC_ALL": "en_US.UTF-8"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: output, as: UTF8.self)
    }

    func entryNames(_ archive: URL) throws -> [String] {
        try bsdtar(["-tf", archive.path]).split(separator: "\n").map(String.init)
    }

    static let quarantineName = "com.apple.quarantine"

    static func setQuarantine(_ value: String, on url: URL) -> Bool {
        setxattr(url.path, quarantineName, Array(value.utf8), value.utf8.count, 0, 0) == 0
    }

    static func quarantine(on url: URL) -> String? {
        var buffer = [UInt8](repeating: 0, count: 256)
        let count = getxattr(url.path, quarantineName, &buffer, buffer.count, 0, XATTR_NOFOLLOW)
        return count > 0 ? String(decoding: buffer.prefix(count), as: UTF8.self) : nil
    }
}
