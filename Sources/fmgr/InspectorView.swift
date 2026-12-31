import AppKit
import FmgrCore

enum FolderSizeDisplayState: Equatable {
    case idle
    case calculating
    case loaded(FolderSizeResult)
    case unavailable
}

enum GitStatusDisplayState: Equatable {
    case hidden
    case branch(String)
    case checking(String)
    case loaded(String)
    case unavailable(String)
}

@MainActor
final class InspectorView: NSView {
    let scrollView = NSScrollView()
    let docView = InspectorDocView()
    let previewContainer = InspectorPreviewWell()
    let previewImageView = NSImageView()
    var previewWidthConstraint: NSLayoutConstraint!
    var previewHeightConstraint: NSLayoutConstraint!
    var previewImageInsets: [NSLayoutConstraint] = []
    let nameLabel = NSTextField(labelWithString: "")
    let kindLabel = NSTextField(labelWithString: "")
    let rowsStack = NSStackView()
    let richInfoView = InspectorRichInfoView()
    let folderSizeButton = InspectorCalcButton(title: "Calculate")
    let folderSizeValueLabel = NSTextField(labelWithString: "")
    let folderSizeNoteLabel = NSTextField(labelWithString: "")
    var folderSizeState: FolderSizeDisplayState = .idle
    let tagsRow = InspectorTagsRow()
    let gitRow = NSStackView()
    let gitValueLabel = NSTextField(labelWithString: "")
    let gitValueStack = NSStackView()
    let gitStatusButton = InspectorCalcButton(title: "Check Status")
    var gitCheckButtonWidth: CGFloat = 0
    private(set) var gitStatusState: GitStatusDisplayState = .hidden
    let actionsSeparator = FmgrTheme.hairlineView(horizontal: true)
    let actionBar = NSStackView()

    let quickLookButton = InspectorActionButton(title: "Quick Look", symbol: "eye")
    let revealButton = InspectorActionButton(title: "Reveal", symbol: "arrow.up.forward.app")
    let terminalButton = InspectorActionButton(title: "Terminal", symbol: "terminal")
    let copyPathButton = InspectorActionButton(title: "Copy Path", symbol: "doc.on.doc")

    var onQuickLook: (() -> Void)?
    var onReveal: (() -> Void)?
    var onOpenInTerminal: (() -> Void)?
    var onCopyPath: (() -> Void)?
    var onCalculateFolderSize: (() -> Void)?
    var onCheckGitStatus: (() -> Void)?

    private let dateFormatter: DateFormatter = { let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd HH:mm"; return fmt }()
    private let sizeFormatter: ByteCountFormatter = { let fmt = ByteCountFormatter(); fmt.countStyle = .file; return fmt }()
    private let exactByteFormatter: NumberFormatter = { let fmt = NumberFormatter(); fmt.numberStyle = .decimal; return fmt }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayout()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func layout() {
        updateGitRowLayout()
        super.layout()
    }

    /// Git has its own row with an on-demand status button, so it is left out of the rich info rows.
    func updateRichInfo(_ metadata: FileRichMetadata?, pdfPageCount: Int?) {
        updateGitStatus(metadata?.gitSummary.map(GitStatusDisplayState.branch) ?? .hidden)
        let withoutGit = metadata.map {
            FileRichMetadata(
                sha256Prefix: $0.sha256Prefix, textLineCount: $0.textLineCount,
                markdownHeading: $0.markdownHeading, textSnippet: $0.textSnippet,
                isOfficeLocked: $0.isOfficeLocked, pptxSlideCount: $0.pptxSlideCount,
                pptxFirstTitle: $0.pptxFirstTitle, xlsxSheetNames: $0.xlsxSheetNames, zipSummary: $0.zipSummary
            )
        }
        richInfoView.render(withoutGit, pdfPageCount: pdfPageCount)
    }

    func updateGitStatus(_ state: GitStatusDisplayState) {
        gitStatusState = state
        gitRow.isHidden = state == .hidden
        gitStatusButton.isEnabled = true
        gitStatusButton.title = "Check Status"
        switch state {
        case .hidden:
            gitValueLabel.stringValue = ""
        case let .branch(branch):
            gitValueLabel.stringValue = branch
            gitStatusButton.isHidden = false
        case let .checking(branch):
            gitValueLabel.stringValue = branch
            gitStatusButton.isHidden = false
            gitStatusButton.isEnabled = false
            gitStatusButton.title = "Checking…"
        case let .loaded(summary):
            gitValueLabel.stringValue = summary
            gitStatusButton.isHidden = true
        case let .unavailable(branch):
            gitValueLabel.stringValue = "\(branch) · Unavailable"
            gitStatusButton.isHidden = false
        }
        gitValueLabel.toolTip = gitValueLabel.stringValue
        updateGitRowLayout()
    }

    func updateFolderSize(_ state: FolderSizeDisplayState) {
        folderSizeState = state
        applyFolderSizeState()
    }

    func applyFolderSizeState() {
        switch folderSizeState {
        case .idle:
            folderSizeButton.isHidden = false
            folderSizeButton.isEnabled = true
            folderSizeButton.title = "Calculate"
            folderSizeValueLabel.isHidden = true
            folderSizeNoteLabel.isHidden = true
        case .calculating:
            folderSizeButton.isHidden = true
            folderSizeValueLabel.isHidden = false
            folderSizeValueLabel.stringValue = "Calculating…"
            folderSizeValueLabel.textColor = FmgrTheme.secondaryInk
            folderSizeValueLabel.toolTip = "Calculating recursive folder size"
            folderSizeNoteLabel.isHidden = true
        case let .loaded(result):
            folderSizeButton.isHidden = true
            folderSizeValueLabel.isHidden = false
            folderSizeValueLabel.stringValue = result.formattedSummary
            folderSizeValueLabel.textColor = .labelColor
            folderSizeValueLabel.toolTip = result.tooltipText
            if let note = result.detailNote {
                folderSizeNoteLabel.stringValue = note
                folderSizeNoteLabel.isHidden = false
            } else {
                folderSizeNoteLabel.isHidden = true
            }
        case .unavailable:
            folderSizeButton.isHidden = true
            folderSizeValueLabel.isHidden = false
            folderSizeValueLabel.stringValue = "Unavailable"
            folderSizeValueLabel.textColor = FmgrTheme.secondaryInk
            folderSizeValueLabel.toolTip = nil
            folderSizeNoteLabel.isHidden = true
        }
    }

    func setPreviewImage(_ image: NSImage, isThumbnail: Bool) {
        previewImageView.image = image
        if isThumbnail {
            let fit = GridThumbnailKey.aspectFitSize(imageSize: image.size, maxBox: CGSize(width: 228, height: 280))
            let pad: CGFloat = 6
            previewWidthConstraint.constant = fit.width + pad * 2
            previewHeightConstraint.constant = fit.height + pad * 2
            updatePreviewImageInsets(pad)
            previewImageView.layer?.cornerRadius = 7
            previewImageView.layer?.masksToBounds = true
        } else {
            resetPreviewWellToIconSize()
            previewImageView.layer?.cornerRadius = 0
            previewImageView.layer?.masksToBounds = false
        }
        previewContainer.needsDisplay = true
    }

    private func resetPreviewWellToIconSize() {
        previewWidthConstraint.constant = 112
        previewHeightConstraint.constant = 112
        updatePreviewImageInsets(12)
    }

    private func updatePreviewImageInsets(_ pad: CGFloat) {
        guard previewImageInsets.count == 4 else { return }
        previewImageInsets[0].constant = pad
        previewImageInsets[1].constant = -pad
        previewImageInsets[2].constant = pad
        previewImageInsets[3].constant = -pad
    }

    func showPlaceholder(name: String, path: String, icon: NSImage) {
        setPreviewImage(icon, isThumbnail: false)
        nameLabel.stringValue = name
        kindLabel.stringValue = "Loading…"
        rebuildRows([("Path", path, nil)])
    }

    func showMultiSelection(summary: SelectionSummary) {
        resetPreviewWellToIconSize()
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
        resetPreviewWellToIconSize()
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

        rebuildRows(items, insertFolderSizeAfterItems: metadata.isTraversableDirectory)
    }

    @objc func quickLookClicked() { onQuickLook?() }
    @objc func revealClicked() { onReveal?() }
    @objc func terminalClicked() { onOpenInTerminal?() }
    @objc func copyPathClicked() { onCopyPath?() }
    @objc func calculateFolderSizeClicked() { onCalculateFolderSize?() }
    @objc func checkGitStatusClicked() { onCheckGitStatus?() }
}
