import AppKit
import FmgrCore

extension PaneViewController {
    func buildLayout() {
        view.wantsLayer = true

        cardView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cardView)
        NSLayoutConstraint.activate([
            cardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            cardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            cardView.topAnchor.constraint(equalTo: view.topAnchor),
            cardView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        miniHeader.wantsLayer = true
        miniHeader.isHidden = true
        miniHeader.translatesAutoresizingMaskIntoConstraints = false
        miniHeaderHeightConstraint = miniHeader.heightAnchor.constraint(equalToConstant: 0)

        topAccent.wantsLayer = true
        topAccent.translatesAutoresizingMaskIntoConstraints = false
        miniIcon.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        miniIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
        miniIcon.translatesAutoresizingMaskIntoConstraints = false

        miniTitleLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        miniTitleLabel.lineBreakMode = .byTruncatingMiddle
        miniTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        miniCountLabel.font = FmgrTheme.monoDigit(size: 10)
        miniCountLabel.textColor = FmgrTheme.secondaryInk
        miniCountLabel.translatesAutoresizingMaskIntoConstraints = false

        closeSplitButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close Split Pane")
        closeSplitButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        closeSplitButton.isBordered = false
        closeSplitButton.contentTintColor = FmgrTheme.secondaryInk
        closeSplitButton.target = self
        closeSplitButton.action = #selector(closeSplitClicked)
        closeSplitButton.toolTip = "Close Split Pane (⌘\\)"
        closeSplitButton.translatesAutoresizingMaskIntoConstraints = false

        miniHeader.addSubview(topAccent)
        miniHeader.addSubview(miniIcon)
        miniHeader.addSubview(miniTitleLabel)
        miniHeader.addSubview(miniCountLabel)
        miniHeader.addSubview(closeSplitButton)

        miniHeaderSeparator.isHidden = true
        findBar.isHidden = true
        findBarHeightConstraint = findBar.heightAnchor.constraint(equalToConstant: 0)
        contentHost.translatesAutoresizingMaskIntoConstraints = false

        let statusSeparator = FmgrTheme.hairlineView(horizontal: true)
        let statusBar = ChassisBarView()
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = FmgrTheme.monoDigit(size: 11)
        statusLabel.textColor = FmgrTheme.secondaryInk
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        pathLabel.font = FmgrTheme.monoDigit(size: 10.5)
        pathLabel.textColor = FmgrTheme.secondaryInk
        pathLabel.lineBreakMode = .byTruncatingHead
        pathLabel.alignment = .right
        pathLabel.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(statusLabel); statusBar.addSubview(pathLabel); statusBar.addSubview(activityLED)

        for sub in [miniHeader, miniHeaderSeparator, findBar, contentHost, statusSeparator, statusBar] {
            cardView.addSubview(sub)
        }

        NSLayoutConstraint.activate([
            miniHeader.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            miniHeader.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            miniHeader.topAnchor.constraint(equalTo: cardView.topAnchor),
            miniHeaderHeightConstraint,

            topAccent.leadingAnchor.constraint(equalTo: miniHeader.leadingAnchor, constant: 8),
            topAccent.trailingAnchor.constraint(equalTo: miniHeader.trailingAnchor, constant: -8),
            topAccent.bottomAnchor.constraint(equalTo: miniHeader.bottomAnchor),
            topAccent.heightAnchor.constraint(equalToConstant: 20),

            miniIcon.leadingAnchor.constraint(equalTo: miniHeader.leadingAnchor, constant: 10),
            miniIcon.centerYAnchor.constraint(equalTo: miniHeader.centerYAnchor),
            miniIcon.widthAnchor.constraint(equalToConstant: 14),
            miniTitleLabel.leadingAnchor.constraint(equalTo: miniIcon.trailingAnchor, constant: 5),
            miniTitleLabel.centerYAnchor.constraint(equalTo: miniHeader.centerYAnchor),
            miniTitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: miniCountLabel.leadingAnchor, constant: -6),
            miniCountLabel.trailingAnchor.constraint(equalTo: closeSplitButton.leadingAnchor, constant: -6),
            miniCountLabel.centerYAnchor.constraint(equalTo: miniHeader.centerYAnchor),
            closeSplitButton.trailingAnchor.constraint(equalTo: miniHeader.trailingAnchor, constant: -8),
            closeSplitButton.centerYAnchor.constraint(equalTo: miniHeader.centerYAnchor),
            closeSplitButton.widthAnchor.constraint(equalToConstant: 16),
            closeSplitButton.heightAnchor.constraint(equalToConstant: 16),

            miniHeaderSeparator.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            miniHeaderSeparator.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            miniHeaderSeparator.topAnchor.constraint(equalTo: miniHeader.bottomAnchor),

            findBar.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            findBar.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            findBar.topAnchor.constraint(equalTo: miniHeaderSeparator.bottomAnchor),
            findBarHeightConstraint,

            contentHost.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            contentHost.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            contentHost.topAnchor.constraint(equalTo: findBar.bottomAnchor),
            contentHost.bottomAnchor.constraint(equalTo: statusSeparator.topAnchor),

            statusSeparator.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            statusSeparator.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            statusSeparator.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            statusBar.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 22),

            statusLabel.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 9),
            statusLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: pathLabel.leadingAnchor, constant: -10),
            pathLabel.trailingAnchor.constraint(equalTo: activityLED.leadingAnchor, constant: -8),
            pathLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            pathLabel.widthAnchor.constraint(lessThanOrEqualTo: statusBar.widthAnchor, multiplier: 0.45),
            activityLED.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -10),
            activityLED.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
        ])
    }

    @objc private func closeSplitClicked() { onCloseSplit?() }

    func createNewFolder() {
        guard let currentPath = session.activeTab(in: side)?.currentPath else { return }
        guard let name = FileActionPrompts.promptForText(window: view.window, title: "New Folder", message: "Enter a name for the new folder in \(DirectoryHistory.displayTitle(for: currentPath)).", initialValue: "Untitled Folder", confirmTitle: "Create") else { return }
        do {
            let url = try LocalFileSystemEngine().createFolder(named: name, in: URL(fileURLWithPath: currentPath))
            session.setSelectedPath(url.path, in: side)
            reloadCurrentDirectory(force: true)
        } catch { FileActionPrompts.showError(message: error.localizedDescription) }
    }

    func renameSelected() {
        let selected = selectedEntries()
        if selected.count > 1 { presentBatchRename(for: selected); return }
        guard let item = selected.first else { return }
        guard let newName = FileActionPrompts.promptForText(window: view.window, title: "Rename", message: "Enter a new name for \"\(item.name)\".", initialValue: item.name, confirmTitle: "Rename", selectStemOnly: !item.isTraversableDirectory) else { return }
        guard newName != item.name else { return }
        do {
            let renamed = try LocalFileSystemEngine().renameItem(at: item.url, to: newName)
            FileUndoRuntime.record(.rename(from: item.url, to: renamed)); session.setSelectedPath(renamed.path, in: side)
            reloadCurrentDirectory(force: true)
        } catch { FileActionPrompts.showError(message: error.localizedDescription) }
    }

    func trashSelected() {
        let selected = selectedEntries()
        guard !selected.isEmpty else { return }
        do {
            let recs = try FileOperations.trashItemsWithRecords(selected.map(\.url))
            if !recs.isEmpty { FileUndoRuntime.record(.trash(items: recs)) }; session.setSelectedPath(nil, in: side)
            reloadCurrentDirectory(force: true)
        } catch { FileActionPrompts.showError(message: error.localizedDescription) }
    }

    func copyCurrentOrSelectedPaths(_ explicit: [FileEntry]? = nil) {
        let targets = explicit ?? selectedEntries()
        let paths = !targets.isEmpty ? targets.map(\.path) : (session.activeTab(in: side).map { [$0.currentPath] } ?? [])
        guard !paths.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    func openInTerminal(_ explicit: [FileEntry]? = nil) {
        let targets = explicit ?? selectedEntries()
        let folderURL: URL
        if let first = targets.first { folderURL = first.isTraversableDirectory ? first.url : first.url.deletingLastPathComponent() }
        else if let current = session.activeTab(in: side)?.currentPath { folderURL = URL(fileURLWithPath: current) }
        else { return }
        NSWorkspace.shared.open([folderURL], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"), configuration: NSWorkspace.OpenConfiguration())
    }

    func revealInFinder(_ explicit: [FileEntry]? = nil) {
        let targets = explicit ?? selectedEntries()
        let urls = targets.isEmpty ? selectedURLsOrCurrentDirectory() : targets.map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }
}

@MainActor
final class PaneCardView: NSView {
    private var isActiveHighlight = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func setActiveBorder(_ active: Bool) {
        isActiveHighlight = active
        needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.borderWidth = 0
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// Subtle bottom neon horizon indicator with horizontal fade mask so edges never clip abruptly.
@MainActor
final class ActivePaneNeonView: NSView {
    private let bloomLayer = CAGradientLayer()
    private let bloomFadeMask = CAGradientLayer()
    private let lineLayer = CAGradientLayer()
    private var isActive = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        bloomLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        bloomLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        bloomFadeMask.startPoint = CGPoint(x: 0.0, y: 0.5)
        bloomFadeMask.endPoint = CGPoint(x: 1.0, y: 0.5)
        bloomFadeMask.colors = [NSColor.clear.cgColor, NSColor.white.cgColor, NSColor.white.cgColor, NSColor.clear.cgColor]
        bloomFadeMask.locations = [0.0, 0.22, 0.78, 1.0]
        bloomLayer.mask = bloomFadeMask
        lineLayer.startPoint = CGPoint(x: 0.0, y: 0.5); lineLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        lineLayer.cornerRadius = 0.75
        layer?.addSublayer(bloomLayer); layer?.addSublayer(lineLayer)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func setActive(_ active: Bool, appearance: NSAppearance) {
        isActive = active
        isHidden = !active
        guard active else { return }
        let cobalt = FmgrTheme.activePaneLED
        let c100 = FmgrTheme.cgColor(cobalt, for: appearance)
        let c0 = FmgrTheme.cgColor(cobalt.withAlphaComponent(0), for: appearance)
        let bloomTop = FmgrTheme.cgColor(cobalt.withAlphaComponent(0.24), for: appearance)
        bloomLayer.colors = [bloomTop, c0]
        lineLayer.colors = [c0, c100, c100, c0]
        lineLayer.locations = [0.0, 0.20, 0.80, 1.0]
        lineLayer.shadowColor = c100
        lineLayer.shadowRadius = 7
        lineLayer.shadowOpacity = 0.65
        lineLayer.shadowOffset = .zero
    }

    override func layout() {
        super.layout()
        bloomLayer.frame = bounds
        bloomFadeMask.frame = bloomLayer.bounds
        lineLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1.5)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        setActive(isActive, appearance: effectiveAppearance)
    }
}

@MainActor
final class ChassisBarView: NSView {
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); wantsLayer = true }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.clear.cgColor }
}

@MainActor
final class PaneRootView: NSView {
    var onClickInside: (() -> Void)?
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); wantsLayer = true }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.clear.cgColor }
    override func mouseDown(with event: NSEvent) { onClickInside?(); super.mouseDown(with: event) }
}
