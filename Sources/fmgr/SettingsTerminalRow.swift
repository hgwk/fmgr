import AppKit
import FmgrCore

/// Shared terminal app launcher honoring `SessionSnapshot.preferredTerminalBundleID`.
@MainActor
enum TerminalLauncher {
    static func openDirectory(_ url: URL, preferredBundleID: String?) {
        let folder = LocalFileSystemEngine().directoryExists(at: url) ? url : url.deletingLastPathComponent()
        let urlProvider: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        let resolvedID = TerminalAppOptions.resolveBundleID(preferred: preferredBundleID, urlProvider: urlProvider)
        let appURL = urlProvider(resolvedID) ?? URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([folder], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Compact `Open in Terminal` popup selector inside `Settings… (⌘,)`.
@MainActor
final class SettingsTerminalRow: NSView {
    private let session: SessionController
    private let label = NSTextField(labelWithString: "Open in Terminal")
    private let popup = NSPopUpButton(frame: .zero, pullsDown: false)

    init(session: SessionController) {
        self.session = session
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    private func setup() {
        label.font = .systemFont(ofSize: 12.5)
        label.textColor = .labelColor
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false

        popup.controlSize = .small
        popup.font = .systemFont(ofSize: 12)
        popup.setAccessibilityLabel("Preferred terminal application")
        popup.toolTip = "Choose which terminal app handles Open in Terminal actions"
        popup.target = self
        popup.action = #selector(selectionChanged)
        popup.translatesAutoresizingMaskIntoConstraints = false
        populateItems()

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)

        let stack = NSStackView(views: [label, spacer, popup])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            popup.widthAnchor.constraint(greaterThanOrEqualToConstant: 190),
        ])
    }

    private func populateItems() {
        popup.removeAllItems()
        let urlProvider: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        popup.addItem(withTitle: "System Default (Terminal)")
        popup.lastItem?.representedObject = ""

        for option in TerminalAppOptions.detected(urlProvider: urlProvider)
        where option.bundleID != TerminalAppOptions.defaultBundleID {
            popup.addItem(withTitle: option.name)
            popup.lastItem?.representedObject = option.bundleID
        }

        let resolved = TerminalAppOptions.resolveBundleID(
            preferred: session.preferredTerminalBundleID,
            urlProvider: urlProvider
        )
        if resolved == TerminalAppOptions.defaultBundleID {
            popup.selectItem(at: 0)
        } else if let idx = popup.itemArray.firstIndex(where: { ($0.representedObject as? String) == resolved }) {
            popup.selectItem(at: idx)
        } else {
            popup.selectItem(at: 0)
        }
    }

    @objc private func selectionChanged() {
        let raw = (popup.selectedItem?.representedObject as? String) ?? ""
        session.setPreferredTerminal(bundleID: raw.isEmpty ? nil : raw)
    }
}
