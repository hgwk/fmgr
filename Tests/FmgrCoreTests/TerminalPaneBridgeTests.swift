import Foundation
import Testing
@testable import FmgrCore

@Suite("TerminalPaneBridge")
struct TerminalPaneBridgeTests {
    @Test("parseBlocksJSON parses terminal blocks, skips non-terminal and hidden blocks, and rejects bad JSON")
    func parsesBlocksJSON() throws {
        let valid = """
        {
          "blocks": [
            { "block_id": "block:01a2963c-9359-7470-8025-9cd74c37abc123", "label": "agent", "flavor": "com.superlogical.terminal.shell", "placement": "placed" },
            { "block_id": "block:hidden-123456", "label": "bg", "flavor": "com.superlogical.terminal.shell", "placement": "hidden" },
            { "block_id": "block:view-654321", "label": "browser", "flavor": "com.superlogical.web", "placement": "placed" }
          ]
        }
        """.data(using: .utf8)!
        let panes = try TerminalPaneBridge.parseBlocksJSON(valid)
        #expect(panes.count == 1)
        #expect(panes[0].label == "agent")
        #expect(panes[0].shortID == "abc123")
        #expect(panes[0].displayTitle == "agent · abc123")

        let empty = #"{"blocks":[]}"#.data(using: .utf8)!
        #expect(try TerminalPaneBridge.parseBlocksJSON(empty).isEmpty)

        #expect(throws: TerminalPaneBridgeError.invalidJSON) {
            _ = try TerminalPaneBridge.parseBlocksJSON(Data("not json".utf8))
        }
    }

    @Test("formatPathsPayload normalizes NFD Korean to NFC, shell-escapes spaces/quotes, and supports atPrefix")
    func formatsPathsPayload() {
        let nfd = "/Users/demo/프로젝트/문서.md".decomposedStringWithCanonicalMapping
        let nfc = "/Users/demo/프로젝트/문서.md".precomposedStringWithCanonicalMapping
        let spaced = "/Users/demo/My Folder/it's.txt"

        let plain = TerminalPaneBridge.formatPathsPayload([URL(fileURLWithPath: nfd), URL(fileURLWithPath: spaced)], atPrefix: false)
        #expect(plain == "\(nfc) '/Users/demo/My Folder/it'\\''s.txt'")
        #expect(!plain.contains("\n"))

        let withAt = TerminalPaneBridge.formatPathsPayload([URL(fileURLWithPath: nfd), URL(fileURLWithPath: spaced)], atPrefix: true)
        #expect(withAt == "@\(nfc) @'/Users/demo/My Folder/it'\\''s.txt'")
    }

    @Test("findRexBinary locates executable via PATH env and returns nil when absent")
    func findsBinaryInTempPath() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("fmgr-rex-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        #expect(TerminalPaneBridge.findRexBinary(homeDirectory: tempDir, pathEnv: tempDir.path) == nil)

        let fakeRex = tempDir.appendingPathComponent("rex")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: fakeRex)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeRex.path)

        let found = TerminalPaneBridge.findRexBinary(homeDirectory: tempDir, pathEnv: tempDir.path)
        #expect(found?.path == fakeRex.path)
    }

    @Test("displayTitle falls back to shell when label is blank")
    func displayTitleFallback() {
        let info = TerminalPaneInfo(id: "block:0000123456", label: "   ", flavor: "terminal", placement: "placed")
        #expect(info.shortID == "123456")
        #expect(info.displayTitle == "shell · 123456")
        #expect(info.backend == .rex)
    }

    @Test("parseTmuxPanesOutput parses valid rows, skips blank or malformed lines, and tags tmux backend")
    func parsesTmuxOutput() {
        let raw = """
        %3\tmain:0.1\tzsh
        %7\tdev:1.0\t
        malformed-line

        \tmissing-id\tnvim
        %9\t\tnvim
        """
        let panes = TerminalPaneBridge.parseTmuxPanesOutput(raw)
        #expect(panes.count == 2)
        #expect(panes[0].id == "%3")
        #expect(panes[0].label == "main:0.1 (zsh)")
        #expect(panes[0].backend == .tmux)
        #expect(panes[0].displayTitle == "main:0.1 (zsh) · %3")
        #expect(panes[1].id == "%7")
        #expect(panes[1].label == "dev:1.0")
    }

    @Test("findTmuxBinary locates executable via PATH env and returns nil when absent")
    func findsTmuxInTempPath() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("fmgr-tmux-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        #expect(TerminalPaneBridge.findTmuxBinary(pathEnv: tempDir.path, commonDirs: []) == nil)

        let fakeTmux = tempDir.appendingPathComponent("tmux")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: fakeTmux)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeTmux.path)
        #expect(TerminalPaneBridge.findTmuxBinary(pathEnv: tempDir.path, commonDirs: [])?.path == fakeTmux.path)
    }

    @Test("TerminalAppOptions detects installed candidates and falls back to Terminal when preferred is missing")
    func terminalAppDetectionAndFallback() {
        let installed: Set<String> = ["com.apple.Terminal", "com.mitchellh.ghostty"]
        let provider: (String) -> URL? = { installed.contains($0) ? URL(fileURLWithPath: "/Applications/Fake.app") : nil }
        let detected = TerminalAppOptions.detected(urlProvider: provider)
        #expect(detected.map(\.bundleID) == ["com.apple.Terminal", "com.mitchellh.ghostty"])
        #expect(TerminalAppOptions.resolveBundleID(preferred: "com.mitchellh.ghostty", urlProvider: provider) == "com.mitchellh.ghostty")
        #expect(TerminalAppOptions.resolveBundleID(preferred: "com.example.missing", urlProvider: provider) == "com.apple.Terminal")
        #expect(TerminalAppOptions.resolveBundleID(preferred: nil, urlProvider: provider) == "com.apple.Terminal")
    }

    @Test("SessionSnapshot persists preferredTerminalBundleID and decodes legacy JSON as nil")
    func preferredTerminalCodable() throws {
        var snap = SessionController.defaultSnapshot(homePath: "/tmp")
        #expect(snap.preferredTerminalBundleID == nil)
        snap.preferredTerminalBundleID = "com.mitchellh.ghostty"
        let encoded = try JSONEncoder().encode(snap)
        let decoded = try JSONDecoder().decode(SessionSnapshot.self, from: encoded)
        #expect(decoded.preferredTerminalBundleID == "com.mitchellh.ghostty")

        var dict = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        dict.removeValue(forKey: "preferredTerminalBundleID")
        let legacyData = try JSONSerialization.data(withJSONObject: dict)
        let legacyDecoded = try JSONDecoder().decode(SessionSnapshot.self, from: legacyData)
        #expect(legacyDecoded.preferredTerminalBundleID == nil)
    }
}
