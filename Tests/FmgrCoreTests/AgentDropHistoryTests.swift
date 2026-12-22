import Foundation
import Testing
@testable import FmgrCore

@Suite("AgentDropHistory and CLI inbox metadata")
struct AgentDropHistoryTests {
    @Test("records newest-first and caps at 10 entries")
    func newestFirstAndCap() {
        var history = AgentDropHistory()
        for idx in 1...13 {
            history.record(
                path: "/tmp/file-\(idx).txt",
                sender: idx % 2 == 0 ? " agent-\(idx) " : "   ",
                note: idx == 13 ? "  final draft  " : nil,
                actionSummary: "open file-\(idx).txt",
                timestamp: Date(timeIntervalSince1970: TimeInterval(idx))
            )
        }

        #expect(history.records.count == 10)
        #expect(history.records.first?.path == "/tmp/file-13.txt")
        #expect(history.records.first?.sender == nil)
        #expect(history.records.first?.note == "final draft")
        #expect(history.records[1].sender == "agent-12")
        #expect(history.records.last?.path == "/tmp/file-4.txt")

        history.clear()
        #expect(history.records.isEmpty)
    }

    @Test("RemoteCommand decodes legacy JSON without from/note and round-trips metadata")
    func remoteCommandBackwardCompatibility() throws {
        let legacyJSON = """
        {"action":"open","path":"/tmp/doc","newTab":true,"split":false}
        """
        let decoded = try JSONDecoder().decode(RemoteCommand.self, from: Data(legacyJSON.utf8))
        #expect(decoded.action == .open)
        #expect(decoded.path == "/tmp/doc")
        #expect(decoded.from == nil)
        #expect(decoded.note == nil)
        #expect(decoded.descriptionSummary == "open doc")

        let modern = RemoteCommand(
            action: .open,
            path: "/tmp",
            selectPath: "/tmp/a.md",
            newTab: true,
            from: "alice",
            note: "final draft"
        )
        let data = try JSONEncoder().encode(modern)
        let roundTrip = try JSONDecoder().decode(RemoteCommand.self, from: data)
        #expect(roundTrip == modern)
        #expect(roundTrip.descriptionSummary.contains("a.md"))
        #expect(roundTrip.descriptionSummary.contains("alice"))
        #expect(roundTrip.descriptionSummary.contains("final draft"))
    }

    @Test("CLI parser supports --from and --note on open and validates missing values")
    func cliParseFromAndNote() throws {
        let cmd = try FmgrCLICommand.parse(arguments: [
            "open", "--from", "alice", "--note", "final draft", "-n", "/tmp/a.md",
        ])
        #expect(cmd == .open(path: "/tmp/a.md", newTab: true, split: false, from: "alice", note: "final draft"))

        let shorthand = try FmgrCLICommand.parse(arguments: ["--from", "bot", "-s", "/tmp/b.txt"])
        #expect(shorthand == .open(path: "/tmp/b.txt", newTab: false, split: true, from: "bot", note: nil))

        let plain = try FmgrCLICommand.parse(arguments: ["open", "/tmp/c.txt"])
        #expect(plain == .open(path: "/tmp/c.txt", newTab: false, split: false, from: nil, note: nil))

        #expect(throws: FmgrCLIError.missingValue("--from")) {
            _ = try FmgrCLICommand.parse(arguments: ["open", "--from"])
        }
        #expect(throws: FmgrCLIError.missingValue("--note")) {
            _ = try FmgrCLICommand.parse(arguments: ["open", "--note"])
        }
    }
}
