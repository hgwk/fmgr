import Foundation

/// Failure output shared by every `--json` command: `{"error":"<message>"}` on stdout, the usual
/// `fmgr: <message>` line on stderr, and a non-zero exit code.
enum FmgrCLIJSONFailure {
    private struct Payload: Encodable {
        let error: String
        let running: Bool?
    }

    /// Looks at the raw arguments so that parse errors are covered too. After `--`, everything is a path.
    static func isRequested(by arguments: [String]) -> Bool {
        arguments.prefix { $0 != "--" }.contains("--json")
    }

    static func addingPayload(to result: FmgrCLIResult) -> FmgrCLIResult {
        guard result.exitCode != 0, result.stdout.isEmpty else { return result }
        var message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if message.hasPrefix("fmgr: ") { message.removeFirst("fmgr: ".count) }
        return FmgrCLIResult(exitCode: result.exitCode, stdout: payload(error: message), stderr: result.stderr)
    }

    /// `running` is only set by `fmgr current`, whose failure output had that key first.
    static func payload(error: String, running: Bool? = nil) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = (try? encoder.encode(Payload(error: error, running: running))) ?? Data("{\"error\":\"unknown\"}".utf8)
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}
