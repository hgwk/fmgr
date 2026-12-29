import Foundation

public enum StashError: Error, LocalizedError, Equatable, Sendable {
    case noExistingItems
    case zipFailed(exitCode: Int32, message: String)

    public var errorDescription: String? {
        switch self {
        case .noExistingItems:
            return "No existing stashed items to archive."
        case let .zipFailed(code, message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return "zip failed with exit code \(code)." }
            // zip warns once per unreadable file, so the full text can be thousands of lines.
            return "zip failed: " + String(trimmed.prefix(400)) + (trimmed.count > 400 ? "…" : "")
        }
    }
}

public struct StashEntry: Equatable, Sendable {
    public let path: String
    public let name: String
    public let isDirectory: Bool
    public let exists: Bool

    public init(path: String, name: String, isDirectory: Bool, exists: Bool) {
        self.path = path
        self.name = name
        self.isDirectory = isDirectory
        self.exists = exists
    }
}

/// In-memory ordered set of file/folder references for the temporary Stash shelf.
public struct StashState: Equatable, Sendable {
    public private(set) var paths: [String] = []

    public init(paths: [String] = []) {
        _ = add(paths)
    }

    public static func canonicalKey(_ path: String) -> String {
        DirectoryHistory.normalize(path).precomposedStringWithCanonicalMapping
    }

    public func contains(_ path: String) -> Bool {
        let key = Self.canonicalKey(path)
        return paths.contains { Self.canonicalKey($0) == key }
    }

    @discardableResult
    public mutating func add(_ newPaths: [String]) -> Int {
        var added = 0
        for raw in newPaths {
            let normalized = DirectoryHistory.normalize(raw)
            guard !contains(normalized) else { continue }
            paths.append(normalized)
            added += 1
        }
        return added
    }

    public mutating func remove(path: String) {
        let key = Self.canonicalKey(path)
        paths.removeAll { Self.canonicalKey($0) == key }
    }

    public mutating func remove(_ targets: [String]) {
        let keys = Set(targets.map(Self.canonicalKey))
        paths.removeAll { keys.contains(Self.canonicalKey($0)) }
    }

    public mutating func clear() {
        paths.removeAll()
    }

    public func entries(fileManager: FileManager = .default) -> [StashEntry] {
        paths.map { path in
            var isDir: ObjCBool = false
            let exists = fileManager.fileExists(atPath: path, isDirectory: &isDir)
            return StashEntry(
                path: path,
                name: DirectoryHistory.displayTitle(for: path),
                isDirectory: exists && isDir.boolValue,
                exists: exists
            )
        }
    }

    public static func archiveURL(
        in directory: URL,
        baseName: String = "Stash",
        exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        FileOperations.uniqueDestinationURL(for: "\(baseName).zip", in: directory, exists: exists)
    }

    /// Zips existing stashed items via a symlink staging directory so duplicate basenames never collide
    /// and no extra file copy is created before running `/usr/bin/zip`.
    /// Names are passed as `./name` so one starting with `-` is never read as a zip option (`-m` deletes sources).
    public static func createZip(from sourcePaths: [String], to destinationURL: URL) throws {
        let fm = FileManager.default
        let existing = sourcePaths.map(DirectoryHistory.normalize).filter { fm.fileExists(atPath: $0) }
        guard !existing.isEmpty else {
            throw StashError.noExistingItems
        }

        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("fmgr-stash-zip-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        var stagedNames: [String] = []
        for path in existing {
            let sourceURL = URL(fileURLWithPath: path)
            let stagedURL = FileOperations.uniqueDestinationURL(
                for: sourceURL.lastPathComponent,
                in: stagingDir,
                exists: { (try? fm.attributesOfItem(atPath: $0.path)) != nil }
            )
            try fm.createSymbolicLink(atPath: stagedURL.path, withDestinationPath: sourceURL.path)
            stagedNames.append(stagedURL.lastPathComponent)
        }

        let destinationExisted = fm.fileExists(atPath: destinationURL.path)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = stagingDir
        process.arguments = ["-r", "-q", destinationURL.path] + stagedNames.map { "./" + $0 }
        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()

        // Drain stderr while zip runs: a full pipe buffer would block zip forever.
        let errBuffer = StderrBuffer()
        let drained = DispatchGroup()
        drained.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBuffer.set(errPipe.fileHandleForReading.readDataToEndOfFile())
            drained.leave()
        }
        process.waitUntilExit()
        drained.wait()

        guard process.terminationStatus == 0 else {
            if !destinationExisted { try? fm.removeItem(at: destinationURL) }
            let errText = String(decoding: errBuffer.snapshot(), as: UTF8.self)
            throw StashError.zipFailed(exitCode: process.terminationStatus, message: errText)
        }
    }

    private final class StderrBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func set(_ value: Data) { lock.lock(); data = value; lock.unlock() }
        func snapshot() -> Data { lock.lock(); defer { lock.unlock() }; return data }
    }
}
