import AppKit
import FmgrCore

@MainActor
final class SettingsSheetController: NSWindowController {
    static let sheetIdentifier = NSUserInterfaceItemIdentifier("fmgr.settingsSheet")

    private let session: SessionController
    private let env: SettingsEnvironment
    private var selfRetain: SettingsSheetController?

    private let cliStatusLabel = NSTextField(wrappingLabelWithString: "")
    private let cliHintLabel = NSTextField(wrappingLabelWithString: "")
    private let cliButton = NSButton(title: "Link CLI", target: nil, action: nil)
    private let skillStatusLabel = NSTextField(wrappingLabelWithString: "")
    private let skillFeedbackLabel = NSTextField(wrappingLabelWithString: "")
    private let skillSetupButton = NSButton(title: "Set Up / Update", target: nil, action: nil)
    private let skillRemoveButton = NSButton(title: "Remove", target: nil, action: nil)
    private let signingStatusLabel = NSTextField(wrappingLabelWithString: "Checking…")
    private let copyInstallButton = NSButton(title: "Copy Install Command", target: nil, action: nil)
    private let autoNestCheck = NSButton(checkboxWithTitle: "Auto-nest subfolders in Bookmarks", target: nil, action: nil)
    private let sidecarsCheck = NSButton(checkboxWithTitle: "Fold sidecars & Office lock files (⌃⌘M)", target: nil, action: nil)
    private let versionsCheck = NSButton(checkboxWithTitle: "Fold older file versions (⌃⌘V)", target: nil, action: nil)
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

    private func buildUI(in panel: NSWindow) {
        let root = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        panel.contentView = root

        cliButton.bezelStyle = .rounded; cliButton.target = self; cliButton.action = #selector(linkCLIClicked)
        cliButton.setAccessibilityLabel("Link fmgr CLI to ~/.local/bin/fmgr")
        cliButton.toolTip = "Create or update symlink at ~/.local/bin/fmgr"
        cliStatusLabel.font = .systemFont(ofSize: 12)
        cliHintLabel.font = .systemFont(ofSize: 11); cliHintLabel.textColor = FmgrTheme.secondaryInk

        skillSetupButton.bezelStyle = .rounded; skillSetupButton.target = self; skillSetupButton.action = #selector(setupSkillClicked)
        skillSetupButton.setAccessibilityLabel("Set up or update AI agent skill")
        skillRemoveButton.bezelStyle = .rounded; skillRemoveButton.target = self; skillRemoveButton.action = #selector(removeSkillClicked)
        skillRemoveButton.setAccessibilityLabel("Remove AI agent skill")
        skillStatusLabel.font = .systemFont(ofSize: 12); skillStatusLabel.textColor = FmgrTheme.secondaryInk
        skillFeedbackLabel.font = .systemFont(ofSize: 11); skillFeedbackLabel.isHidden = true

        copyInstallButton.bezelStyle = .rounded; copyInstallButton.target = self; copyInstallButton.action = #selector(copyInstallClicked)
        copyInstallButton.setAccessibilityLabel("Copy stable-signed install command")
        copyInstallButton.toolTip = SettingsStatus.defaultInstallCommand
        signingStatusLabel.font = .systemFont(ofSize: 12); signingStatusLabel.textColor = FmgrTheme.secondaryInk
        let signingNote = NSTextField(wrappingLabelWithString: "See README.md → Signing and permissions for a free local certificate.")
        signingNote.font = .systemFont(ofSize: 11); signingNote.textColor = FmgrTheme.secondaryInk

        for (cb, sel, tip) in [
            (autoNestCheck, #selector(autoNestToggled), "Nest bookmarked subfolders under their nearest bookmarked parent"),
            (sidecarsCheck, #selector(sidecarsToggled), "Hide ~$ Office locks and JSON sidecars"),
            (versionsCheck, #selector(versionsToggled), "Collapse older _v01 / -v2 siblings under the latest version"),
        ] {
            cb.target = self; cb.action = sel; cb.font = .systemFont(ofSize: 12.5); cb.toolTip = tip
        }

        let sections = NSStackView(views: [
            makeSection("CLI  (~/.local/bin/fmgr)", [row(cliStatusLabel, [cliButton]), cliHintLabel]),
            FmgrTheme.hairlineView(horizontal: true),
            makeSection("Agent Skill", [row(skillStatusLabel, [skillSetupButton, skillRemoveButton]), skillFeedbackLabel]),
            FmgrTheme.hairlineView(horizontal: true),
            makeSection("Signing & Permissions", [row(signingStatusLabel, [copyInstallButton]), signingNote]),
            FmgrTheme.hairlineView(horizontal: true),
            makeSection("Indicator Colors", [SettingsMarkColorsView(session: session)]),
            FmgrTheme.hairlineView(horizontal: true),
            makeSection("Defaults", [autoNestCheck, sidecarsCheck, versionsCheck, SettingsTerminalRow(session: session)]),
        ])
        sections.orientation = .vertical
        sections.alignment = .leading
        sections.spacing = 14
        sections.translatesAutoresizingMaskIntoConstraints = false

        let versionLabel = NSTextField(labelWithString: "fmgr \(env.appVersion)")
        versionLabel.font = FmgrTheme.monoDigit(size: 11)
        versionLabel.textColor = FmgrTheme.secondaryInk

        let doneButton = NSButton(title: "Done", target: self, action: #selector(doneClicked))
        doneButton.keyEquivalent = "\r"
        doneButton.bezelStyle = .rounded
        doneButton.setAccessibilityLabel("Close Settings")

        let footerDivider = FmgrTheme.hairlineView(horizontal: true)
        let footer = NSStackView(views: [versionLabel, NSView(), doneButton])
        footer.orientation = .horizontal; footer.alignment = .centerY
        footer.translatesAutoresizingMaskIntoConstraints = false

        for sub in [sections, footerDivider, footer] { root.addSubview(sub) }
        NSLayoutConstraint.activate([
            sections.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            sections.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            sections.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            footerDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerDivider.topAnchor.constraint(equalTo: sections.bottomAnchor, constant: 18),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            footer.topAnchor.constraint(equalTo: footerDivider.bottomAnchor, constant: 12),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
        ])
        for v in sections.arrangedSubviews { v.widthAnchor.constraint(equalTo: sections.widthAnchor).isActive = true }
    }

    private func fitSheetHeight(_ panel: NSWindow) {
        guard let root = panel.contentView else { return }
        root.layoutSubtreeIfNeeded()
        let fitted = root.fittingSize
        panel.setContentSize(NSSize(width: 540, height: max(360, ceil(fitted.height))))
    }

    private func makeSection(_ title: String, _ items: [NSView]) -> NSStackView {
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 12, weight: .semibold)
        heading.textColor = .labelColor
        let stack = NSStackView(views: [heading] + items)
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        for item in items { item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return stack
    }

    private func row(_ label: NSView, _ buttons: [NSButton]) -> NSStackView {
        for btn in buttons {
            btn.setContentHuggingPriority(.required, for: .horizontal)
            btn.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let s = NSStackView(views: [label, spacer] + buttons)
        s.orientation = .horizontal; s.alignment = .centerY; s.spacing = 8
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }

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

    @objc private func linkCLIClicked() {
        do { try env.linkCLI() } catch {
            cliHintLabel.isHidden = false
            cliHintLabel.stringValue = error.localizedDescription
            cliHintLabel.textColor = SettingsEnvironment.warningColor
            return
        }
        refreshCLI()
    }

    @objc private func setupSkillClicked() {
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

    @objc private func removeSkillClicked() {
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

    @objc private func copyInstallClicked() {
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

    @objc private func autoNestToggled() { session.toggleAutoNestBookmarks() }
    @objc private func sidecarsToggled() { session.toggleFoldSidecars() }
    @objc private func versionsToggled() { session.toggleFoldOlderVersions() }
    @objc private func doneClicked() {
        guard let sheet = window else { return }
        sheet.sheetParent?.endSheet(sheet)
    }
}
