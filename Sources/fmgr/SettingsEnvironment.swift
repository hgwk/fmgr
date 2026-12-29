import AppKit
import FmgrCore

@MainActor
struct SettingsEnvironment {
    var inspectCLI: () -> CLILinkStatus
    var isLocalBinOnPATH: () -> Bool
    var linkCLI: () throws -> Void
    var skillStatus: () -> FmgrSkillStatus
    var setupSkill: () throws -> FmgrSkillOperationResult
    var removeSkill: () throws -> FmgrSkillOperationResult
    var readSigningStatus: @Sendable () -> CodeSigningStatus
    var appVersion: String

    static var live: SettingsEnvironment {
        let linkURL = SettingsStatus.defaultCLILinkURL()
        let binPath = Bundle.main.executableURL?.path ?? "/Applications/fmgr.app/Contents/MacOS/fmgr"
        let appURL = Bundle.main.bundleURL
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "dev"
        return SettingsEnvironment(
            inspectCLI: { SettingsStatus.inspectCLILink(linkURL: linkURL, expectedBinaryPath: binPath) },
            isLocalBinOnPATH: { SettingsStatus.isDirectoryOnPATH("~/.local/bin") },
            linkCLI: { try SettingsStatus.linkCLI(linkURL: linkURL, targetBinaryPath: binPath) },
            skillStatus: { FmgrSkillInstaller.status() },
            setupSkill: { try FmgrSkillInstaller.setup() },
            removeSkill: { try FmgrSkillInstaller.remove() },
            readSigningStatus: {
                guard let output = SettingsStatus.readDesignatedRequirement(appURL: appURL) else { return .unknown }
                return SettingsStatus.classifyDesignatedRequirement(output)
            },
            appVersion: version
        )
    }

    static let warningColor = NSColor(name: nil) { @Sendable app in
        let m = app.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
        return (m == .darkAqua || m == .vibrantDark) ? .systemOrange : NSColor(hex: 0xB84E00)
    }

    static let positiveColor = NSColor(name: nil) { @Sendable app in
        let m = app.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
        return (m == .darkAqua || m == .vibrantDark) ? .systemGreen : NSColor(hex: 0x1E7A38)
    }
}

extension MainWindowController {
    @objc func openSettingsAction(_ sender: Any?) {
        guard let hostWindow = window else { return }
        if hostWindow.sheets.contains(where: { $0.identifier == SettingsSheetController.sheetIdentifier }) { return }
        SettingsSheetController(session: session).present(over: hostWindow)
    }
}
