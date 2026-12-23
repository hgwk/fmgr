import Foundation

public struct TerminalPaneInfo: Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let flavor: String
    public let placement: String

    public init(id: String, label: String, flavor: String, placement: String) {
        self.id = id
        self.label = label
        self.flavor = flavor
        self.placement = placement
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
    case commandFailed(String)
    case timedOut
    case invalidJSON

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound: return "rex CLI not found"
        case let .commandFailed(message): return message.isEmpty ? "rex command failed" : message
        case .timedOut: return "rex command timed out"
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
        let fm = FileManager.default
        if let pathEnv {
            for component in pathEnv.split(separator: ":") where !component.isEmpty {
                let candidate = URL(fileURLWithPath: String(component)).appendingPathComponent("rex")
                if fm.isExecutableFile(atPath: candidate.path) {
                    return candidate
                }
            }
        }
        let fallback = homeDirectory.appendingPathComponent(relativeAppBinary)
        return fm.isExecutableFile(atPath: fallback.path) ? fallback : nil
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
        var data = Data()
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
            outBuf.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBuf.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        if exitSem.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            process.terminate()
            throw TerminalPaneBridgeError.timedOut
        }
        _ = group.wait(timeout: .now() + 0.5)

        if process.terminationStatus != 0 {
            let errText = String(data: errBuf.data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw TerminalPaneBridgeError.commandFailed(errText)
        }
        return outBuf.data
    }
}
