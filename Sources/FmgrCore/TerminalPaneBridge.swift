import Foundation

public enum TerminalBackend: String, Equatable, Sendable {
    case rex
    case tmux
}

public struct TerminalPaneInfo: Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let flavor: String
    public let placement: String
    public let backend: TerminalBackend

    public init(id: String, label: String, flavor: String, placement: String, backend: TerminalBackend = .rex) {
        self.id = id
        self.label = label
        self.flavor = flavor
        self.placement = placement
        self.backend = backend
    }

    public var shortID: String {
        String(id.suffix(6))
    }

    public var displayTitle: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "shell" : trimmed
        return "\(title) · \(shortID)"
    }
}

public enum TerminalPaneBridgeError: LocalizedError, Equatable, Sendable {
    case binaryNotFound
    case tmuxNotFound
    case commandFailed(String)
    case timedOut
    case invalidJSON

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound: return "rex CLI not found"
        case .tmuxNotFound: return "tmux CLI not found"
        case let .commandFailed(message): return message.isEmpty ? "Terminal command failed" : message
        case .timedOut: return "Terminal command timed out"
        case .invalidJSON: return "Unable to parse rex block list"
        }
    }
}

public enum TerminalPaneBridge {
    private static let relativeAppBinary =
        "Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"

    private static let shellSpecialChars = CharacterSet(
        charactersIn: " \t\n\r'\"\\$`()[]&;|<>#*?!~"
    )

    public static func findRexBinary(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        pathEnv: String? = ProcessInfo.processInfo.environment["PATH"]
    ) -> URL? {
        findExecutable(named: "rex", pathEnv: pathEnv, extraPaths: [homeDirectory.appendingPathComponent(relativeAppBinary).path])
    }

    public static func findTmuxBinary(
        pathEnv: String? = ProcessInfo.processInfo.environment["PATH"],
        commonDirs: [String] = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
    ) -> URL? {
        findExecutable(named: "tmux", pathEnv: pathEnv, extraPaths: commonDirs.map { ($0 as NSString).appendingPathComponent("tmux") })
    }

    private static func findExecutable(named name: String, pathEnv: String?, extraPaths: [String]) -> URL? {
        let fm = FileManager.default
        if let pathEnv {
            for component in pathEnv.split(separator: ":") where !component.isEmpty {
                let candidate = URL(fileURLWithPath: String(component)).appendingPathComponent(name)
                if fm.isExecutableFile(atPath: candidate.path) { return candidate }
            }
        }
        for path in extraPaths where fm.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    public static func parseBlocksJSON(_ data: Data) throws -> [TerminalPaneInfo] {
        struct Payload: Decodable {
            struct RawBlock: Decodable {
                let block_id: String
                let label: String?
                let flavor: String?
                let placement: String?
            }
            let blocks: [RawBlock]
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else {
            throw TerminalPaneBridgeError.invalidJSON
        }
        return decoded.blocks.compactMap { raw in
            let flavor = raw.flavor ?? ""
            let placement = raw.placement ?? "placed"
            guard flavor.lowercased().contains("terminal"),
                  placement.lowercased() != "hidden" else {
                return nil
            }
            return TerminalPaneInfo(
                id: raw.block_id,
                label: raw.label ?? "shell",
                flavor: flavor,
                placement: placement
            )
        }
    }

    public static func formatPathsPayload(_ urls: [URL], atPrefix: Bool = false) -> String {
        urls.map { url in
            let normalized = PathCopyFormatter.nfcNormalize(DirectoryHistory.normalize(url.path))
            let escaped = shellEscapeIfNeeded(normalized)
            return atPrefix ? "@\(escaped)" : escaped
        }
        .joined(separator: " ")
    }

    public static func parseTmuxPanesOutput(_ text: String) -> [TerminalPaneInfo] {
        text.split(whereSeparator: \.isNewline).compactMap { rawLine in
            let parts = rawLine.split(separator: "\t", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
            let cmd = parts.count >= 3 ? parts[2] : ""
            let label = cmd.isEmpty ? parts[1] : "\(parts[1]) (\(cmd))"
            return TerminalPaneInfo(id: parts[0], label: label, flavor: "terminal", placement: "tmux", backend: .tmux)
        }
    }

    public static func listPanes(
        rexURL: URL? = findRexBinary(),
        timeoutSeconds: TimeInterval = 2.0
    ) throws -> [TerminalPaneInfo] {
        guard let rexURL else { throw TerminalPaneBridgeError.binaryNotFound }
        let data = try runProcess(
            executable: rexURL,
            arguments: ["block", "ls", "--autostart=false", "--json"],
            timeoutSeconds: timeoutSeconds
        )
        return try parseBlocksJSON(data)
    }

    public static func listTmuxPanes(
        tmuxURL: URL? = findTmuxBinary(),
        timeoutSeconds: TimeInterval = 2.0
    ) throws -> [TerminalPaneInfo] {
        guard let tmuxURL else { throw TerminalPaneBridgeError.tmuxNotFound }
        let data = try runProcess(
            executable: tmuxURL,
            arguments: ["list-panes", "-a", "-F", "#{pane_id}\t#{session_name}:#{window_index}.#{pane_index}\t#{pane_current_command}"],
            timeoutSeconds: timeoutSeconds
        )
        return parseTmuxPanesOutput(String(data: data, encoding: .utf8) ?? "")
    }

    public static func listAllPanes(
        rexURL: URL? = findRexBinary(),
        tmuxURL: URL? = findTmuxBinary(),
        timeoutSeconds: TimeInterval = 2.0
    ) -> [TerminalPaneInfo] {
        var found: [TerminalPaneInfo] = []
        if let rexURL, let rexPanes = try? listPanes(rexURL: rexURL, timeoutSeconds: timeoutSeconds) {
            found.append(contentsOf: rexPanes)
        }
        if let tmuxURL, let tmuxPanes = try? listTmuxPanes(tmuxURL: tmuxURL, timeoutSeconds: timeoutSeconds) {
            found.append(contentsOf: tmuxPanes)
        }
        return found
    }

    public static func sendPaths(
        _ urls: [URL],
        to pane: TerminalPaneInfo,
        atPrefix: Bool = false,
        rexURL: URL? = findRexBinary(),
        tmuxURL: URL? = findTmuxBinary(),
        timeoutSeconds: TimeInterval = 2.0
    ) throws {
        switch pane.backend {
        case .rex:
            try sendPaths(urls, toBlockID: pane.id, atPrefix: atPrefix, rexURL: rexURL, timeoutSeconds: timeoutSeconds)
        case .tmux:
            guard let tmuxURL else { throw TerminalPaneBridgeError.tmuxNotFound }
            let payload = formatPathsPayload(urls, atPrefix: atPrefix)
            guard !payload.isEmpty else { return }
            // Send literal text without Enter so the user controls submission.
            _ = try runProcess(
                executable: tmuxURL,
                arguments: ["send-keys", "-l", "-t", pane.id, "--", payload],
                timeoutSeconds: timeoutSeconds
            )
        }
    }

    public static func sendPaths(
        _ urls: [URL],
        toBlockID blockID: String,
        atPrefix: Bool = false,
        rexURL: URL? = findRexBinary(),
        timeoutSeconds: TimeInterval = 2.0
    ) throws {
        guard let rexURL else { throw TerminalPaneBridgeError.binaryNotFound }
        let payload = formatPathsPayload(urls, atPrefix: atPrefix)
        guard !payload.isEmpty else { return }
        // Never append a newline or Enter keystroke — keep the user in control of submitting.
        _ = try runProcess(
            executable: rexURL,
            arguments: ["send", "-b", blockID, "--", payload],
            timeoutSeconds: timeoutSeconds
        )
    }

    public static func openInRexSplit(
        directory: URL,
        rexURL: URL? = findRexBinary(),
        timeoutSeconds: TimeInterval = 2.0
    ) throws {
        guard let rexURL else { throw TerminalPaneBridgeError.binaryNotFound }
        _ = try runProcess(
            executable: rexURL,
            arguments: ["split", "-c", directory.path],
            timeoutSeconds: timeoutSeconds
        )
    }

    private static func shellEscapeIfNeeded(_ path: String) -> String {
        guard path.rangeOfCharacter(from: shellSpecialChars) != nil else {
            return path
        }
        let escaped = path.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }

    private final class PipeBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func set(_ value: Data) { lock.lock(); data = value; lock.unlock() }
        func snapshot() -> Data { lock.lock(); defer { lock.unlock() }; return data }
    }

    private static func runProcess(
        executable: URL,
        arguments: [String],
        timeoutSeconds: TimeInterval
    ) throws -> Data {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let outBuf = PipeBuffer()
        let errBuf = PipeBuffer()
        let group = DispatchGroup()
        let exitSem = DispatchSemaphore(value: 0)

        process.terminationHandler = { _ in exitSem.signal() }
        try process.run()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outBuf.set(outPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBuf.set(errPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }

        if exitSem.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            process.stopAfterTimeout(exited: exitSem)
            throw TerminalPaneBridgeError.timedOut
        }
        _ = group.wait(timeout: .now() + 0.5)

        if process.terminationStatus != 0 {
            let errText = String(data: errBuf.snapshot(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw TerminalPaneBridgeError.commandFailed(errText)
        }
        return outBuf.snapshot()
    }
}
