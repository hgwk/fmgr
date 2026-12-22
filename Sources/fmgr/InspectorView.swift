import AppKit
import FmgrCore

@MainActor
final class InspectorView: NSView {
    private let scrollView = NSScrollView()
    private let docView = InspectorDocView()
    private let previewContainer = InspectorPreviewWell()
    private let previewImageView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let kindLabel = NSTextField(labelWithString: "")
    private let rowsStack = NSStackView()
    private let richInfoView = InspectorRichInfoView()
    private let actionsSeparator = FmgrTheme.hairlineView(horizontal: true)
    private let actionBar = NSStackView()

    private let quickLookButton = InspectorView.makeActionButton(title: "Quick Look", symbol: "eye")
    private let revealButton = InspectorView.makeActionButton(title: "Reveal", symbol: "arrow.up.forward.app")
    private let terminalButton = InspectorView.makeActionButton(title: "Terminal", symbol: "terminal")
    private let copyPathButton = InspectorView.makeActionButton(title: "Copy Path", symbol: "doc.on.doc")

    var onQuickLook: (() -> Void)?
    var onReveal: (() -> Void)?
    var onOpenInTerminal: (() -> Void)?
    var onCopyPath: (() -> Void)?

    private let dateFormatter: DateFormatter = { let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd HH:mm"; return fmt }()
    private let sizeFormatter: ByteCountFormatter = { let fmt = ByteCountFormatter(); fmt.countStyle = .file; return fmt }()
    private let exactByteFormatter: NumberFormatter = { let fmt = NumberFormatter(); fmt.numberStyle = .decimal; return fmt }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func updateRichInfo(_ metadata: FileRichMetadata?, pdfPageCount: Int?) { richInfoView.render(metadata, pdfPageCount: pdfPageCount) }

    func setPreviewImage(_ image: NSImage, isThumbnail: Bool) {
        previewImageView.image = image
        previewImageView.layer?.cornerRadius = isThumbnail ? 8 : 0
        previewImageView.layer?.masksToBounds = isThumbnail
        previewContainer.needsDisplay = true
    }

    func showPlaceholder(name: String, path: String, icon: NSImage) {
        setPreviewImage(icon, isThumbnail: false)
        nameLabel.stringValue = name
        kindLabel.stringValue = "Loading…"
        rebuildRows([("Path", path, nil)])
    }

    func showMultiSelection(summary: SelectionSummary) {
        previewImageView.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Multiple Selection")
        previewImageView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 48, weight: .light)
        previewImageView.contentTintColor = FmgrTheme.secondaryInk
        previewImageView.layer?.cornerRadius = 0
        previewImageView.layer?.masksToBounds = false
        nameLabel.stringValue = "\(summary.totalCount) items selected"
        kindLabel.stringValue = "Multiple items"

        var items: [(String, String, String?)] = []
        if summary.fileCount > 0 { items.append(("Files", "\(summary.fileCount)", nil)) }
        if summary.folderCount > 0 { items.append(("Folders", "\(summary.folderCount)", nil)) }
        if summary.fileCount > 0 {
            let formatted = sizeFormatter.string(fromByteCount: summary.totalFileBytes)
            let exact = exactByteFormatter.string(from: NSNumber(value: summary.totalFileBytes)).map { "\($0) bytes" }
            items.append(("Total Size", formatted, exact))
        }
        if let parent = summary.parentDirectoryPath {
            items.append(("Location", VisitHistory.compactPath(parent), parent))
        }
        rebuildRows(items)
    }

    func showEmptyState() {
        previewImageView.image = NSImage(systemSymbolName: "doc.questionmark", accessibilityDescription: "No Selection")
        previewImageView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 42, weight: .light)
        previewImageView.contentTintColor = .tertiaryLabelColor
        nameLabel.stringValue = "No Selection"
        kindLabel.stringValue = ""
        rebuildRows([])
    }

    func render(metadata: FileMetadata, imagePixelSize: (width: Int, height: Int)?, showHidden: Bool) {
        previewImageView.symbolConfiguration = nil
        previewImageView.contentTintColor = nil
        nameLabel.stringValue = metadata.name
        kindLabel.stringValue = metadata.kind

        var items: [(String, String, String?)] = []
        if let visible = metadata.visibleChildCount, let hidden = metadata.hiddenChildCount {
            let text = showHidden ? "\(visible + hidden)" : (hidden > 0 ? "\(visible) (+\(hidden) hidden)" : "\(visible)")
            items.append(("Items", text, nil))
        } else if let childCount = metadata.childCount {
            items.append(("Items", "\(childCount)", nil))
        } else if let size = metadata.sizeBytes {
            let formatted = sizeFormatter.string(fromByteCount: size)
            let exact = exactByteFormatter.string(from: NSNumber(value: size)).map { "\($0) bytes" }
            items.append(("Size", formatted, exact))
        }

        if let dims = imagePixelSize { items.append(("Dimensions", "\(dims.width) × \(dims.height) px", nil)) }
        if let created = metadata.createdAt { items.append(("Created", dateFormatter.string(from: created), nil)) }
        if let modified = metadata.modifiedAt { items.append(("Modified", dateFormatter.string(from: modified), nil)) }
        if let accessed = metadata.lastAccessedAt { items.append(("Accessed", dateFormatter.string(from: accessed), nil)) }
        if let perms = metadata.posixPermissions { items.append(("Permissions", perms, nil)) }
        if let target = metadata.symlinkTarget { items.append(("Target", target, target)) }
        items.append(("Path", metadata.path, metadata.path))

        rebuildRows(items)
    }

    private func rebuildRows(_ items: [(key: String, value: String, tooltip: String?)]) {
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for item in items {
            rowsStack.addArrangedSubview(makeRow(key: item.key, value: item.value, tooltip: item.tooltip))
        }
    }

    private func makeRow(key: String, value: String, tooltip: String?) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = 8

        let keyLabel = NSTextField(labelWithString: key)
        keyLabel.font = .systemFont(ofSize: 11, weight: .medium)
        keyLabel.textColor = FmgrTheme.secondaryInk
        keyLabel.alignment = .right
        keyLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        keyLabel.translatesAutoresizingMaskIntoConstraints = false
        keyLabel.widthAnchor.constraint(equalToConstant: 72).isActive = true

        let isWrappablePath = key == "Path" || key == "Target"
        let valueLabel = isWrappablePath ? NSTextField(wrappingLabelWithString: value) : NSTextField(labelWithString: value)
        let usesMono = key == "Permissions" || key == "Size" || key == "Items" || key == "Dimensions" || key == "Created" || key == "Modified" || key == "Accessed"
        valueLabel.font = usesMono ? FmgrTheme.monoDigit(size: key == "Permissions" ? 10.5 : 11) : .systemFont(ofSize: 11)
        valueLabel.textColor = .labelColor
        valueLabel.isSelectable = true
        valueLabel.lineBreakMode = isWrappablePath ? .byCharWrapping : .byTruncatingTail
        valueLabel.maximumNumberOfLines = isWrappablePath ? 0 : 1
        valueLabel.toolTip = tooltip ?? value
        valueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        valueLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        row.addArrangedSubview(keyLabel)
        row.addArrangedSubview(valueLabel)
        return row
    }

    private func setup() {
        let floating = FloatingPanelView(edge: .right)
        floating.translatesAutoresizingMaskIntoConstraints = false
        addSubview(floating)
        let effect = floating.contentContainer

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.backgroundColor = .clear
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        docView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = docView

        previewContainer.wantsLayer = true
        previewContainer.translatesAutoresizingMaskIntoConstraints = false
        previewImageView.imageScaling = .scaleProportionallyUpOrDown
        previewImageView.wantsLayer = true
        previewImageView.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(previewImageView)

        nameLabel.font = .systemFont(ofSize: 13.5, weight: .semibold)
        nameLabel.alignment = .center
        nameLabel.isSelectable = true
        nameLabel.lineBreakMode = .byCharWrapping
        nameLabel.maximumNumberOfLines = 3
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        kindLabel.font = .systemFont(ofSize: 11.5)
        kindLabel.textColor = .secondaryLabelColor
        kindLabel.alignment = .center
        kindLabel.lineBreakMode = .byTruncatingTail

        let headerSep = FmgrTheme.hairlineView(horizontal: true)

        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 6
        rowsStack.translatesAutoresizingMaskIntoConstraints = false

        let contentStack = NSStackView(views: [previewContainer, nameLabel, kindLabel, headerSep, rowsStack, richInfoView])
        contentStack.orientation = .vertical; contentStack.alignment = .centerX; contentStack.spacing = 9
        contentStack.edgeInsets = NSEdgeInsets(top: 16, left: 14, bottom: 16, right: 14)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(contentStack)

        for (btn, sel) in [
            (quickLookButton, #selector(quickLookClicked)), (revealButton, #selector(revealClicked)),
            (terminalButton, #selector(terminalClicked)), (copyPathButton, #selector(copyPathClicked)),
        ] { btn.target = self; btn.action = sel }

        let topButtons = NSStackView(views: [quickLookButton, revealButton])
        topButtons.orientation = .horizontal; topButtons.distribution = .fillEqually; topButtons.spacing = 8; topButtons.translatesAutoresizingMaskIntoConstraints = false
        let bottomButtons = NSStackView(views: [terminalButton, copyPathButton])
        bottomButtons.orientation = .horizontal; bottomButtons.distribution = .fillEqually; bottomButtons.spacing = 8; bottomButtons.translatesAutoresizingMaskIntoConstraints = false

        for btn in [quickLookButton, revealButton, terminalButton, copyPathButton] {
            btn.setContentHuggingPriority(.defaultLow, for: .horizontal)
            btn.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }

        actionBar.orientation = .vertical
        actionBar.alignment = .width
        actionBar.spacing = 8
        actionBar.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        actionBar.addArrangedSubview(topButtons)
        actionBar.addArrangedSubview(bottomButtons)
        actionBar.translatesAutoresizingMaskIntoConstraints = false

        effect.addSubview(scrollView)
        effect.addSubview(actionsSeparator)
        effect.addSubview(actionBar)

        NSLayoutConstraint.activate([
            floating.leadingAnchor.constraint(equalTo: leadingAnchor),
            floating.trailingAnchor.constraint(equalTo: trailingAnchor),
            floating.topAnchor.constraint(equalTo: topAnchor),
            floating.bottomAnchor.constraint(equalTo: bottomAnchor),

            scrollView.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: effect.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: actionsSeparator.topAnchor),

            docView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            docView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            docView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            contentStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            contentStack.topAnchor.constraint(equalTo: docView.topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),

            previewContainer.widthAnchor.constraint(equalToConstant: 112),
            previewContainer.heightAnchor.constraint(equalToConstant: 112),
            previewImageView.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor, constant: 12),
            previewImageView.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor, constant: -12),
            previewImageView.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 12),
            previewImageView.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor, constant: -12),

            nameLabel.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),
            kindLabel.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),
            headerSep.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),
            rowsStack.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),
            richInfoView.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),

            actionsSeparator.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            actionsSeparator.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            actionsSeparator.bottomAnchor.constraint(equalTo: actionBar.topAnchor),

            actionBar.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            actionBar.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            actionBar.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            topButtons.widthAnchor.constraint(equalTo: actionBar.widthAnchor, constant: -28),
            bottomButtons.widthAnchor.constraint(equalTo: actionBar.widthAnchor, constant: -28),
            quickLookButton.widthAnchor.constraint(equalTo: revealButton.widthAnchor),
            terminalButton.widthAnchor.constraint(equalTo: copyPathButton.widthAnchor),
        ])
    }

    private static func makeActionButton(title: String, symbol: String) -> NSButton {
        InspectorActionButton(title: title, symbol: symbol)
    }

    @objc private func quickLookClicked() { onQuickLook?() }
    @objc private func revealClicked() { onReveal?() }
    @objc private func terminalClicked() { onOpenInTerminal?() }
    @objc private func copyPathClicked() { onCopyPath?() }
}

private final class InspectorDocView: NSView {
    override var isFlipped: Bool { true }
}
