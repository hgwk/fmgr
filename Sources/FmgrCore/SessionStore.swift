import Foundation

public enum SessionLoadResult: Sendable {
    case loaded(SessionSnapshot)
    case missing
    case corrupt(any Error)
}

public enum SessionStoreError: Error, LocalizedError, Equatable, Sendable {
    case noWorkspaces
    case corruptSession(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .noWorkspaces:
            return "Session contains no workspaces"
        case let .corruptSession(path, reason):
            return "Cannot read session file \(path): \(reason) The file was left unchanged; repair it or move it aside, then retry."
        }
    }
}

public struct SessionStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL = SessionStore.defaultFileURL()) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL() -> URL {
        if let override = ProcessInfo.processInfo.environment["FMGR_SESSION_PATH"], !override.isEmpty {
            return URL(fileURLWithPath: DirectoryHistory.normalize(override))
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return support
            .appendingPathComponent("com.hgwk.fmgr", isDirectory: true)
            .appendingPathComponent("session.json")
    }

    public func load() -> SessionSnapshot? {
        guard case let .loaded(snapshot) = loadResult() else { return nil }
        return snapshot
    }

    /// Separates "no session yet" from "a session exists but cannot be used", so callers never overwrite the latter.
    public func loadResult() -> SessionLoadResult {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .missing
        } catch {
            return .corrupt(error)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let snapshot = try decoder.decode(SessionSnapshot.self, from: data)
            guard !snapshot.workspaces.isEmpty else { return .corrupt(SessionStoreError.noWorkspaces) }
            return .loaded(snapshot)
        } catch {
            return .corrupt(error)
        }
    }

    /// Renames the unusable session file to `<name>.corrupt-<unix_ts>` beside the original.
    @discardableResult
    public func moveCorruptFileAside(now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        let directory = fileURL.deletingLastPathComponent()
        let baseName = "\(fileURL.lastPathComponent).corrupt-\(Int(now.timeIntervalSince1970))"
        var target = directory.appendingPathComponent(baseName)
        var suffix = 2
        while fm.fileExists(atPath: target.path) {
            target = directory.appendingPathComponent("\(baseName)-\(suffix)")
            suffix += 1
        }
        try fm.moveItem(at: fileURL, to: target)
        return target
    }

    public func save(_ snapshot: SessionSnapshot) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }
}
