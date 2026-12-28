import AppKit
import FmgrCore

/// Collapsible floating shelf holding temporary file/folder references for batch actions and drag-out.
@MainActor
final class StashTrayView: NSView {
    static let expandedHeight: CGFloat = 78

    private let cardView = NSView()
    private let trayIcon = NSImageView()
    private let countLabel = NSTextField(labelWithString: "0")
    private let dragAllPill = StashDragAllView()
    private let copyHereButton = StashTrayView.makeActionButton("Copy Here")
    private let moveHereButton = StashTrayView.makeActionButton("Move Here")
    private let zipHereButton = StashTrayView.makeActionButton("Zip Here…")
    private let copyPathsButton = StashTrayView.makeActionButton("Copy Paths")
    private let clearButton = StashTrayView.makeActionButton("Clear")
    private let closeButton = NSButton()
    private let scrollView = NSScrollView()
    private let chipStack = NSStackView()
    private let emptyLabel = NSTextField(labelWithString: "Drop files here or press ⌘E to stash selection")
    private var entries: [StashEntry] = []
    private var isDropHighlighted = false

    var onAddURLs: (([URL]) -> Void)?
    var onRemovePath: ((String) -> Void)?
    var onCopyHere: (() -> Void)?
    var onMoveHere: (() -> Void)?
    var onZipHere: (() -> Void)?
    var onCopyPaths: (() -> Void)?
    var onClear: (() -> Void)?
    var onClose: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setupUI()
        registerForDraggedTypes([.fileURL])
        update(entries: [])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    private func setupUI() {
        cardView.wantsLayer = true
        cardView.layer?.cornerRadius = 10
        cardView.layer?.borderWidth = 0.5
        cardView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(cardView)

        trayIcon.image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: "Stash")
        trayIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        trayIcon.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: "STASH")
        titleLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        titleLabel.textColor = FmgrTheme.secondaryInk
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        countLabel.font = FmgrTheme.monoDigit(size: 10, weight: .semibold)
        countLabel.textColor = FmgrTheme.accentText
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        dragAllPill.translatesAutoresizingMaskIntoConstraints = false

        copyHereButton.target = self; copyHereButton.action = #selector(copyHereClicked)
        moveHereButton.target = self; moveHereButton.action = #selector(moveHereClicked)
        zipHereButton.target = self; zipHereButton.action = #selector(zipHereClicked)
        copyPathsButton.target = self; copyPathsButton.action = #selector(copyPathsClicked)
        clearButton.target = self; clearButton.action = #selector(clearClicked)

        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close Stash")
        closeButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        closeButton.isBordered = false
        closeButton.contentTintColor = FmgrTheme.secondaryInk
        closeButton.target = self; closeButton.action = #selector(closeClicked)
        closeButton.toolTip = "Hide Stash (⇧⌘B)"
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        let actionsStack = NSStackView(views: [copyHereButton, moveHereButton, zipHereButton, copyPathsButton, clearButton, closeButton])
        actionsStack.orientation = .horizontal
        actionsStack.alignment = .centerY
        actionsStack.spacing = 8
        actionsStack.translatesAutoresizingMaskIntoConstraints = false

        let headerDivider = FmgrTheme.hairlineView(horizontal: true)

        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        chipStack.orientation = .horizontal
        chipStack.alignment = .centerY
        chipStack.spacing = 6
        chipStack.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        chipStack.translatesAutoresizingMaskIntoConstraints = false
        let docView = NSView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(chipStack)
        scrollView.documentView = docView

        emptyLabel.font = .systemFont(ofSize: 11.5)
        emptyLabel.textColor = FmgrTheme.secondaryInk
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        for sub in [trayIcon, titleLabel, countLabel, dragAllPill, actionsStack, headerDivider, scrollView, emptyLabel] {
            cardView.addSubview(sub)
        }

        NSLayoutConstraint.activate([
            cardView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            cardView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            cardView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            cardView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            trayIcon.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 10),
            trayIcon.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 7),
            trayIcon.widthAnchor.constraint(equalToConstant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: trayIcon.trailingAnchor, constant: 5),
            titleLabel.centerYAnchor.constraint(equalTo: trayIcon.centerYAnchor),
            countLabel.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 5),
            countLabel.centerYAnchor.constraint(equalTo: trayIcon.centerYAnchor),
            dragAllPill.leadingAnchor.constraint(equalTo: countLabel.trailingAnchor, constant: 10),
            dragAllPill.centerYAnchor.constraint(equalTo: trayIcon.centerYAnchor),

            actionsStack.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -8),
            actionsStack.centerYAnchor.constraint(equalTo: trayIcon.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
            closeButton.heightAnchor.constraint(equalToConstant: 16),

            headerDivider.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            headerDivider.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 26),

            scrollView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),

            chipStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            chipStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            chipStack.topAnchor.constraint(equalTo: docView.topAnchor),
            chipStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
            docView.heightAnchor.constraint(equalTo: scrollView.heightAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
        ])
        refreshAppearance()
    }

    func update(entries: [StashEntry]) {
        self.entries = entries
        countLabel.stringValue = "\(entries.count)"
        let hasAny = !entries.isEmpty
        let existingURLs = entries.filter(\.exists).map { URL(fileURLWithPath: $0.path) }
        let hasExisting = !existingURLs.isEmpty

        trayIcon.contentTintColor = hasAny ? FmgrTheme.cobalt : FmgrTheme.secondaryInk
        dragAllPill.urls = existingURLs
        dragAllPill.alphaValue = hasExisting ? 1.0 : 0.55
        copyHereButton.toolTip = "Copy all existing stashed items into the active folder"
        moveHereButton.toolTip = "Move all existing stashed items into the active folder"
        zipHereButton.toolTip = "Create a zip archive from stashed items in the active folder"
        copyPathsButton.toolTip = "Copy all stashed paths (NFC) to the clipboard"
        clearButton.toolTip = "Remove all items from Stash"
        copyHereButton.isEnabled = hasExisting
        moveHereButton.isEnabled = hasExisting
        zipHereButton.isEnabled = hasExisting
        copyPathsButton.isEnabled = hasAny
        clearButton.isEnabled = hasAny

        chipStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        emptyLabel.isHidden = hasAny
        scrollView.isHidden = !hasAny
        for entry in entries {
            let chip = StashChipView(entry: entry) { [weak self] in
                self?.onRemovePath?(entry.path)
            }
            chipStack.addArrangedSubview(chip)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    private func refreshAppearance() {
        let app = effectiveAppearance
        cardView.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.floatingGlassFill, for: app)
        let border = isDropHighlighted ? FmgrTheme.cobalt : FmgrTheme.hairlineStrong
        cardView.layer?.borderColor = FmgrTheme.cgColor(border, for: app)
        cardView.layer?.borderWidth = isDropHighlighted ? 1.0 : 0.5
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !FileDropHandler.readFileURLs(from: sender).isEmpty else { return [] }
        isDropHighlighted = true; refreshAppearance()
        return .link
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !FileDropHandler.readFileURLs(from: sender).isEmpty else { return [] }
        return .link
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        isDropHighlighted = false; refreshAppearance()
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isDropHighlighted = false; refreshAppearance()
        let urls = FileDropHandler.readFileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onAddURLs?(urls)
        return true
    }

    private static func makeActionButton(_ title: String) -> NSButton {
        let btn = NSButton()
        btn.title = title
        btn.isBordered = false
        btn.font = .systemFont(ofSize: 10.5, weight: .medium)
        btn.contentTintColor = FmgrTheme.secondaryInk
        btn.setContentHuggingPriority(.required, for: .horizontal)
        btn.setContentCompressionResistancePriority(.required, for: .horizontal)
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    @objc private func copyHereClicked() { onCopyHere?() }
    @objc private func moveHereClicked() { onMoveHere?() }
    @objc private func zipHereClicked() { onZipHere?() }
    @objc private func copyPathsClicked() { onCopyPaths?() }
    @objc private func clearClicked() { onClear?() }
    @objc private func closeClicked() { onClose?() }
}

@MainActor
private final class StashDragAllView: NSView, NSDraggingSource {
    var urls: [URL] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 4
        let label = NSTextField(labelWithString: "Drag All")
        label.font = .systemFont(ofSize: 9.5, weight: .semibold)
        label.textColor = FmgrTheme.accentText
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 1.5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1.5),
        ])
        toolTip = "Drag all existing stashed items to Finder, Mail, or another app"
        setAccessibilityElement(true)
        setAccessibilityRole(.handle)
        setAccessibilityLabel("Drag all stashed items")
        layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: effectiveAppearance)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: effectiveAppearance)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.copy, .move] : [.copy]
    }

    override func mouseDragged(with event: NSEvent) {
        guard !urls.isEmpty else { return }
        let items = urls.map { url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = IconCache.shared.icon(forPath: url.path, size: 24)
            item.setDraggingFrame(NSRect(x: 0, y: 0, width: 24, height: 24), contents: icon)
            return item
        }
        beginDraggingSession(with: items, event: event, source: self)
    }
}
