import FmgrCore
import Foundation
import Testing

@Suite("SettingsStatus")
struct SettingsStatusTests {
    @Test("classifies codesign designated requirement output")
    func classifiesDesignatedRequirement() {
        let certOutput = """
        Executable=/Applications/fmgr.app/Contents/MacOS/fmgr
        designated => identifier "com.hgwk.fmgr" and certificate leaf = H"0123456789abcdef"
        """
        #expect(SettingsStatus.classifyDesignatedRequirement(certOutput) == .stableCertificate)

        let adHocOutput = "designated => cdhash H\"deadbeef\""
        #expect(SettingsStatus.classifyDesignatedRequirement(adHocOutput) == .adHoc)

        #expect(SettingsStatus.classifyDesignatedRequirement("") == .unknown)
        #expect(SettingsStatus.classifyDesignatedRequirement("code object is not signed at all") == .unknown)
    }

    @Test("inspects and links CLI symlinks safely in temp dir")
    func inspectsAndLinksCLISymlink() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-settings-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        let binA = root.appendingPathComponent("appA/Contents/MacOS/fmgr").path
        let binB = root.appendingPathComponent("appB/Contents/MacOS/fmgr").path
        let linkURL = root.appendingPathComponent(".local/bin/fmgr")

        #expect(SettingsStatus.inspectCLILink(linkURL: linkURL, expectedBinaryPath: binA) == .notLinked)

        try SettingsStatus.linkCLI(linkURL: linkURL, targetBinaryPath: binA)
        #expect(SettingsStatus.inspectCLILink(linkURL: linkURL, expectedBinaryPath: binA) == .linked)
        #expect(SettingsStatus.inspectCLILink(linkURL: linkURL, expectedBinaryPath: binB) == .linkedElsewhere(target: binA))

        try SettingsStatus.linkCLI(linkURL: linkURL, targetBinaryPath: binB)
        #expect(SettingsStatus.inspectCLILink(linkURL: linkURL, expectedBinaryPath: binB) == .linked)

        // Regular file blocks linking and must never be overwritten.
        let blockedURL = root.appendingPathComponent("blocked/fmgr")
        try fm.createDirectory(at: blockedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("existing".utf8).write(to: blockedURL)
        #expect(SettingsStatus.inspectCLILink(linkURL: blockedURL, expectedBinaryPath: binA) == .blockedByFile)
        #expect(throws: SettingsStatusError.self) {
            try SettingsStatus.linkCLI(linkURL: blockedURL, targetBinaryPath: binA)
        }
        #expect((try? String(contentsOf: blockedURL, encoding: .utf8)) == "existing")
    }

    @Test("checks PATH directory membership with tilde and trailing slash normalization")
    func checksDirectoryOnPATH() {
        let home = URL(fileURLWithPath: "/Users/demo", isDirectory: true)
        #expect(SettingsStatus.isDirectoryOnPATH("~/.local/bin", pathEnv: "/usr/bin:/Users/demo/.local/bin/", homeDirectory: home))
        #expect(SettingsStatus.isDirectoryOnPATH("/Users/demo/.local/bin/", pathEnv: "~/.local/bin:/usr/bin", homeDirectory: home))
        #expect(!SettingsStatus.isDirectoryOnPATH("~/.local/bin", pathEnv: "/usr/bin:/opt/homebrew/bin", homeDirectory: home))
        #expect(!SettingsStatus.isDirectoryOnPATH("~/.local/bin", pathEnv: "", homeDirectory: home))
        #expect(!SettingsStatus.isDirectoryOnPATH("~/.local/bin", pathEnv: nil, homeDirectory: home))
    }
}
