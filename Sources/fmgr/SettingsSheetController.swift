import AppKit
import FmgrCore

@MainActor
final class SettingsSheetController: NSWindowController {
    static let sheetIdentifier = NSUserInterfaceItemIdentifier("fmgr.settingsSheet")

    let session: SessionController
    let env: SettingsEnvironment
    private var selfRetain: SettingsSheetController?

    let cliStatusLabel = NSTextField(wrappingLabelWithString: "")
    let cliHintLabel = NSTextField(wrappingLabelWithString: "")
    let cliButton = NSButton(title: "Link CLI", target: nil, action: nil)
    let skillStatusLabel = NSTextField(wrappingLabelWithString: "")
    let skillFeedbackLabel = NSTextField(wrappingLabelWithString: "")
    let skillSetupButton = NSButton(title: "Set Up / Update", target: nil, action: nil)
    let skillRemoveButton = NSButton(title: "Remove", target: nil, action: nil)
    let signingStatusLabel = NSTextField(wrappingLabelWithString: "Checking…")
    let copyInstallButton = NSButton(title: "Copy Install Command", target: nil, action: nil)
    let autoNestCheck = NSButton(checkboxWithTitle: "Auto-nest subfolders in Bookmarks", target: nil, action: nil)
    let sidecarsCheck = NSButton(checkboxWithTitle: "Fold sidecars & Office lock files (⌃⌘M)", target: nil, action: nil)
    let versionsCheck = NSButton(checkboxWithTitle: "Fold older file versions (⌃⌘V)", target: nil, action: nil)
    private var copyResetWork: DispatchWorkItem?

    init(session: SessionController, env: SettingsEnvironment = .live, preloadedSigning: CodeSigningStatus? = nil) {
        self.session = session
        self.env = env
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Settings"
        panel.identifier = Self.sheetIdentifier
        super.init(window: panel)
        buildUI(in: panel)
        refreshCLI()
        refreshSkill()
        refreshDefaults()
        if let preloadedSigning {
            applySigningStatus(preloadedSigning)
        } else {
            loadSigningStatus()
        }
        fitSheetHeight(panel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func present(over hostWindow: NSWindow) {
        guard let sheet = window else { return }
        selfRetain = self
        hostWindow.beginSheet(sheet) { [weak self] _ in
            self?.copyResetWork?.cancel()
            self?.selfRetain = nil
        }
    }

    override func cancelOperation(_ sender: Any?) { doneClicked() }

    private func refreshCLI() {
        switch env.inspectCLI() {
        case .linked:
            cliStatusLabel.stringValue = "Linked to this app binary"
            cliStatusLabel.textColor = SettingsEnvironment.positiveColor
            cliButton.title = "Linked"; cliButton.isEnabled = false
        case let .linkedElsewhere(target):
            cliStatusLabel.stringValue = "Linked elsewhere → \(target)"
            cliStatusLabel.textColor = SettingsEnvironment.warningColor
            cliButton.title = "Relink CLI"; cliButton.isEnabled = true
        case .notLinked:
            cliStatusLabel.stringValue = "Not linked yet"
            cliStatusLabel.textColor = FmgrTheme.secondaryInk
            cliButton.title = "Link CLI"; cliButton.isEnabled = true
        case .blockedByFile:
            cliStatusLabel.stringValue = "Blocked by an existing regular file or folder at ~/.local/bin/fmgr"
            cliStatusLabel.textColor = SettingsEnvironment.warningColor
            cliButton.title = "Link CLI"; cliButton.isEnabled = false
        }
        let onPATH = env.isLocalBinOnPATH()
        cliHintLabel.isHidden = onPATH
        if !onPATH {
            cliHintLabel.stringValue = "Warning: ~/.local/bin is not on your PATH."
            cliHintLabel.textColor = SettingsEnvironment.warningColor
        }
    }

    private func refreshSkill() {
        let status = env.skillStatus()
        let stubText = status.canonical.state == .installed ? "Stub installed" : (status.canonical.state == .conflict ? "Stub conflict" : "Not installed")
        let linksText = status.links.map { "\($0.label): \($0.state.rawValue)" }.joined(separator: "\n")
        skillStatusLabel.stringValue = "\(stubText)\n\(linksText)"
        let hasConflict = status.canonical.state == .conflict || status.links.contains(where: { $0.state == .conflict })
        skillStatusLabel.textColor = hasConflict ? SettingsEnvironment.warningColor : FmgrTheme.secondaryInk
        skillRemoveButton.isEnabled = status.canonical.state == .installed || status.links.contains(where: { $0.state == .installed })
    }

    private func loadSigningStatus() {
        let reader = env.readSigningStatus
        Task { @MainActor [weak self] in
            let status = await Task.detached(priority: .utility) { reader() }.value
            self?.applySigningStatus(status)
        }
    }

    private func applySigningStatus(_ status: CodeSigningStatus) {
        switch status {
        case .stableCertificate:
            signingStatusLabel.stringValue = "Stable certificate (permissions persist across rebuilds)"
            signingStatusLabel.textColor = SettingsEnvironment.positiveColor
        case .adHoc:
            signingStatusLabel.stringValue = "Ad-hoc signed (cdhash changes on rebuild)"
            signingStatusLabel.textColor = SettingsEnvironment.warningColor
        case .unknown:
            signingStatusLabel.stringValue = "Unsigned or unknown"
            signingStatusLabel.textColor = FmgrTheme.secondaryInk
        }
    }

    private func refreshDefaults() {
        autoNestCheck.state = session.autoNestBookmarksEnabled ? .on : .off
        sidecarsCheck.state = session.isFoldingSidecars ? .on : .off
        versionsCheck.state = session.isFoldingOlderVersions ? .on : .off
    }

    @objc func linkCLIClicked() {
        do { try env.linkCLI() } catch {
            cliHintLabel.isHidden = false
            cliHintLabel.stringValue = error.localizedDescription
            cliHintLabel.textColor = SettingsEnvironment.warningColor
            return
        }
        refreshCLI()
    }

    @objc func setupSkillClicked() {
        do {
            let result = try env.setupSkill()
            skillFeedbackLabel.isHidden = result.warnings.isEmpty
            skillFeedbackLabel.stringValue = result.warnings.joined(separator: " ")
            skillFeedbackLabel.textColor = SettingsEnvironment.warningColor
        } catch {
            skillFeedbackLabel.isHidden = false; skillFeedbackLabel.stringValue = error.localizedDescription
            skillFeedbackLabel.textColor = SettingsEnvironment.warningColor
        }
        refreshSkill()
    }

    @objc func removeSkillClicked() {
        do {
            let result = try env.removeSkill()
            skillFeedbackLabel.isHidden = result.warnings.isEmpty
            skillFeedbackLabel.stringValue = result.warnings.joined(separator: " ")
            skillFeedbackLabel.textColor = SettingsEnvironment.warningColor
        } catch {
            skillFeedbackLabel.isHidden = false; skillFeedbackLabel.stringValue = error.localizedDescription
            skillFeedbackLabel.textColor = SettingsEnvironment.warningColor
        }
        refreshSkill()
    }

    @objc func copyInstallClicked() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(SettingsStatus.defaultInstallCommand, forType: .string)
        copyInstallButton.title = "Copied"
        copyResetWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.copyInstallButton.title = "Copy Install Command" }
        }
        copyResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    @objc func autoNestToggled() { session.toggleAutoNestBookmarks() }
    @objc func sidecarsToggled() { session.toggleFoldSidecars() }
    @objc func versionsToggled() { session.toggleFoldOlderVersions() }
    @objc func doneClicked() {
        guard let sheet = window else { return }
        sheet.sheetParent?.endSheet(sheet)
    }
}
