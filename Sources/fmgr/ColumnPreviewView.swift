import AppKit
import FmgrCore
@preconcurrency import QuickLookThumbnailing

@MainActor
final class ColumnPreviewView: NSView {
    private let previewWell = InspectorPreviewWell()
    private let previewImageView = NSImageView()
    private var previewWidthConstraint: NSLayoutConstraint!
    private var previewHeightConstraint: NSLayoutConstraint!
    private var previewImageInsets: [NSLayoutConstraint] = []
    private let nameLabel = NSTextField(labelWithString: "")
    private let kindLabel = NSTextField(labelWithString: "")
    private let rowsStack = NSStackView()
    private let openButton = InspectorActionButton(title: "Open", symbol: "arrow.up.right.square")
    private let quickLookButton = InspectorActionButton(title: "Quick Look", symbol: "eye")
    private let revealButton = InspectorActionButton(title: "Reveal in Finder", symbol: "arrow.up.forward.app")

    private(set) var entry: FileEntry?
    private var loadGeneration = 0
    private var activeThumbnailRequest: QLThumbnailGenerator.Request?

    var onOpen: ((FileEntry) -> Void)?
    var onQuickLook: ((FileEntry) -> Void)?
    var onReveal: ((FileEntry) -> Void)?

    private let dateFormatter: DateFormatter = {
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd HH:mm"; return fmt
    }()

    private let sizeFormatter: ByteCountFormatter = {
        let fmt = ByteCountFormatter(); fmt.countStyle = .file; return fmt
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func configure(entry: FileEntry) {
        cancelThumbnail()
        loadGeneration += 1
        let generation = loadGeneration
        self.entry = entry

        previewImageView.image = IconCache.shared.icon(for: entry, size: 72)
        previewWidthConstraint.constant = 112
        previewHeightConstraint.constant = 112
        updatePreviewImageInsets(12)
        previewImageView.layer?.cornerRadius = 0
        previewImageView.layer?.masksToBounds = false
        previewWell.needsDisplay = true
        nameLabel.stringValue = entry.name
        kindLabel.stringValue = entry.kind

        var items: [(String, String)] = []
        if let size = entry.size { items.append(("Size", sizeFormatter.string(fromByteCount: size))) }
        if let date = entry.modifiedAt { items.append(("Modified", dateFormatter.string(from: date))) }
        items.append(("Path", VisitHistory.compactPath(entry.path)))
        rebuildRows(items)

        if !entry.isTraversableDirectory {
            requestThumbnail(for: entry.url, generation: generation)
        }
    }

    private func requestThumbnail(for url: URL, generation: Int) {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 480, height: 500),
            scale: scale,
            representationTypes: .thumbnail
        )
        activeThumbnailRequest = request
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            let image = representation?.nsImage
            Task { @MainActor [weak self] in
                guard let self, self.loadGeneration == generation else { return }
                self.activeThumbnailRequest = nil
                guard let image else { return }
                let fit = GridThumbnailKey.aspectFitSize(imageSize: image.size, maxBox: CGSize(width: 228, height: 240))
                let pad: CGFloat = 6
                self.previewWidthConstraint.constant = fit.width + pad * 2
                self.previewHeightConstraint.constant = fit.height + pad * 2
                self.updatePreviewImageInsets(pad)
                self.previewImageView.image = image
                self.previewImageView.layer?.cornerRadius = 7
                self.previewImageView.layer?.masksToBounds = true
                self.previewWell.needsDisplay = true
            }
        }
    }

    private func updatePreviewImageInsets(_ pad: CGFloat) {
        guard previewImageInsets.count == 4 else { return }
        previewImageInsets[0].constant = pad
        previewImageInsets[1].constant = -pad
        previewImageInsets[2].constant = pad
        previewImageInsets[3].constant = -pad
    }

    private func cancelThumbnail() {
        if let activeThumbnailRequest {
            QLThumbnailGenerator.shared.cancel(activeThumbnailRequest)
            self.activeThumbnailRequest = nil
        }
    }

    private func rebuildRows(_ items: [(key: String, value: String)]) {
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for item in items {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .top
            row.spacing = 8

            let keyLabel = NSTextField(labelWithString: item.key)
            keyLabel.font = .systemFont(ofSize: 11, weight: .medium)
            keyLabel.textColor = FmgrTheme.secondaryInk
            keyLabel.alignment = .right
            keyLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            keyLabel.translatesAutoresizingMaskIntoConstraints = false
            keyLabel.widthAnchor.constraint(equalToConstant: 56).isActive = true

            let isPath = item.key == "Path"
            let valueLabel = isPath ? NSTextField(wrappingLabelWithString: item.value) : NSTextField(labelWithString: item.value)
            valueLabel.font = isPath ? .systemFont(ofSize: 11) : FmgrTheme.monoDigit(size: 11)
            valueLabel.textColor = .labelColor
            valueLabel.isSelectable = true
            valueLabel.lineBreakMode = isPath ? .byCharWrapping : .byTruncatingTail
            valueLabel.maximumNumberOfLines = isPath ? 0 : 1
            valueLabel.toolTip = item.value
            valueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            valueLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

            row.addArrangedSubview(keyLabel)
            row.addArrangedSubview(valueLabel)
            rowsStack.addArrangedSubview(row)
        }
    }

    private func setup() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 276).isActive = true

        previewWell.translatesAutoresizingMaskIntoConstraints = false
        previewImageView.imageScaling = .scaleProportionallyUpOrDown
        previewImageView.wantsLayer = true
        previewImageView.translatesAutoresizingMaskIntoConstraints = false
        previewWell.addSubview(previewImageView)

        nameLabel.font = .systemFont(ofSize: 13.5, weight: .semibold)
        nameLabel.alignment = .center
        nameLabel.isSelectable = true
        nameLabel.lineBreakMode = .byCharWrapping
        nameLabel.maximumNumberOfLines = 2

        kindLabel.font = .systemFont(ofSize: 11.5)
        kindLabel.textColor = FmgrTheme.secondaryInk
        kindLabel.alignment = .center

        let divider = FmgrTheme.hairlineView(horizontal: true)

        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 6
        rowsStack.translatesAutoresizingMaskIntoConstraints = false

        for (btn, sel) in [
            (openButton, #selector(openClicked)),
            (quickLookButton, #selector(quickLookClicked)),
            (revealButton, #selector(revealClicked)),
        ] {
            btn.setContentHuggingPriority(.defaultLow, for: .horizontal)
            btn.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            btn.target = self
            btn.action = sel
        }
        quickLookButton.toolTip = "Quick Look (Space)"
        revealButton.toolTip = "Reveal in Finder (⌥⌘R)"

        let topButtonRow = NSStackView(views: [openButton, quickLookButton])
        topButtonRow.orientation = .horizontal
        topButtonRow.distribution = .fillEqually
        topButtonRow.spacing = 8
        topButtonRow.translatesAutoresizingMaskIntoConstraints = false

        let buttonStack = NSStackView(views: [topButtonRow, revealButton])
        buttonStack.orientation = .vertical
        buttonStack.alignment = .width
        buttonStack.spacing = 8
        buttonStack.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [previewWell, nameLabel, kindLabel, divider, rowsStack, buttonStack])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 16, bottom: 20, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        previewWidthConstraint = previewWell.widthAnchor.constraint(equalToConstant: 112)
        previewHeightConstraint = previewWell.heightAnchor.constraint(equalToConstant: 112)
        previewImageInsets = [
            previewImageView.leadingAnchor.constraint(equalTo: previewWell.leadingAnchor, constant: 12),
            previewImageView.trailingAnchor.constraint(equalTo: previewWell.trailingAnchor, constant: -12),
            previewImageView.topAnchor.constraint(equalTo: previewWell.topAnchor, constant: 12),
            previewImageView.bottomAnchor.constraint(equalTo: previewWell.bottomAnchor, constant: -12),
        ]

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            previewWidthConstraint, previewHeightConstraint,
            previewImageInsets[0], previewImageInsets[1], previewImageInsets[2], previewImageInsets[3],
            nameLabel.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            kindLabel.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            divider.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            rowsStack.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            buttonStack.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            topButtonRow.widthAnchor.constraint(equalTo: buttonStack.widthAnchor),
            revealButton.widthAnchor.constraint(equalTo: buttonStack.widthAnchor),
            openButton.widthAnchor.constraint(equalTo: quickLookButton.widthAnchor),
        ])
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    @objc private func openClicked() { guard let entry else { return }; onOpen?(entry) }
    @objc private func quickLookClicked() { guard let entry else { return }; onQuickLook?(entry) }
    @objc private func revealClicked() { guard let entry else { return }; onReveal?(entry) }
}
