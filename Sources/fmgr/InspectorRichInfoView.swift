import AppKit
import FmgrCore

/// Compact recessed Inspector section for SHA-256 prefix, PDF pages, text metrics/snippet, Office lock, and Git status.
@MainActor
final class InspectorRichInfoView: NSView {
    private let stack = NSStackView()
    private let rowsStack = NSStackView()
    private let contentsLabel = NSTextField(labelWithString: "Contents")
    private let snippetContainer = NSView()
    private let snippetScroll = NSScrollView()
    private let snippetTextView = NSTextView()
    private var snippetHeightConstraint: NSLayoutConstraint!

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setup()
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    private func setup() {
        let separator = FmgrTheme.hairlineView(horizontal: true)

        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 7
        rowsStack.translatesAutoresizingMaskIntoConstraints = false

        contentsLabel.font = .systemFont(ofSize: 11, weight: .medium)
        contentsLabel.textColor = FmgrTheme.secondaryInk
        contentsLabel.isHidden = true
        contentsLabel.translatesAutoresizingMaskIntoConstraints = false

        snippetContainer.wantsLayer = true
        snippetContainer.translatesAutoresizingMaskIntoConstraints = false
        snippetScroll.hasVerticalScroller = true
        snippetScroll.autohidesScrollers = true
        snippetScroll.scrollerStyle = .overlay
        snippetScroll.borderType = .noBorder
        snippetScroll.drawsBackground = false
        snippetScroll.translatesAutoresizingMaskIntoConstraints = false

        snippetTextView.isEditable = false
        snippetTextView.isSelectable = true
        snippetTextView.isVerticallyResizable = true
        snippetTextView.isHorizontallyResizable = false
        snippetTextView.autoresizingMask = [.width]
        snippetTextView.minSize = NSSize(width: 0, height: 0)
        snippetTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        snippetTextView.drawsBackground = false
        snippetTextView.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        snippetTextView.textColor = .secondaryLabelColor
        snippetTextView.textContainerInset = NSSize(width: 6, height: 6)
        snippetTextView.textContainer?.widthTracksTextView = true
        snippetScroll.documentView = snippetTextView
        snippetContainer.addSubview(snippetScroll)
        snippetContainer.setContentCompressionResistancePriority(.required, for: .vertical)
        snippetHeightConstraint = snippetContainer.heightAnchor.constraint(equalToConstant: 0)
        snippetHeightConstraint.priority = .required

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(separator)
        stack.addArrangedSubview(rowsStack)
        stack.addArrangedSubview(contentsLabel)
        stack.addArrangedSubview(snippetContainer)
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            separator.widthAnchor.constraint(equalTo: stack.widthAnchor),
            rowsStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
            snippetContainer.widthAnchor.constraint(equalTo: stack.widthAnchor),
            snippetHeightConstraint,
            snippetScroll.leadingAnchor.constraint(equalTo: snippetContainer.leadingAnchor),
            snippetScroll.trailingAnchor.constraint(equalTo: snippetContainer.trailingAnchor),
            snippetScroll.topAnchor.constraint(equalTo: snippetContainer.topAnchor),
            snippetScroll.bottomAnchor.constraint(equalTo: snippetContainer.bottomAnchor),
        ])
        refreshAppearance()
    }

    func render(_ metadata: FileRichMetadata?, pdfPageCount: Int?) {
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        var pairs: [(String, String, NSColor, Bool)] = []
        if let meta = metadata {
            if let sha = meta.sha256Prefix { pairs.append(("SHA-256", sha, .labelColor, true)) }
            if let pages = pdfPageCount { pairs.append(("Pages", "\(pages)", .labelColor, true)) }
            if let slides = meta.pptxSlideCount { pairs.append(("Slides", "\(slides)", .labelColor, true)) }
            if let title = meta.pptxFirstTitle { pairs.append(("Title", title, .labelColor, false)) }
            if let sheets = meta.xlsxSheetNames, !sheets.isEmpty {
                pairs.append(("Sheets", OfficeXMLSummary.formatSheetNames(sheets), .labelColor, false))
            }
            if let zip = meta.zipSummary {
                pairs.append(("Archive", zip.formattedSummary, .labelColor, false))
            }
            if let lines = meta.textLineCount { pairs.append(("Lines", "\(lines)", .labelColor, true)) }
            if let heading = meta.markdownHeading { pairs.append(("Heading", heading, .labelColor, false)) }
            if meta.isOfficeLocked { pairs.append(("Office", "Open in Office", .systemOrange, false)) }
            if let git = meta.gitSummary { pairs.append(("Git", git, .labelColor, true)) }
        } else if let pages = pdfPageCount {
            pairs.append(("Pages", "\(pages)", .labelColor, true))
        }

        let textSnippet = metadata?.textSnippet?.trimmingCharacters(in: .whitespacesAndNewlines)
        let zipContents = metadata?.zipSummary?.formattedContents.trimmingCharacters(in: .whitespacesAndNewlines)
        let isZipPreview = (textSnippet?.isEmpty != false) && (zipContents?.isEmpty == false)
        let previewText = (textSnippet?.isEmpty == false) ? textSnippet : zipContents
        let hasSnippet = previewText.map { !$0.isEmpty } ?? false
        guard !pairs.isEmpty || hasSnippet else {
            isHidden = true
            return
        }

        for (key, value, color, mono) in pairs {
            let row = makeRow(key: key, value: value, color: color, monospaced: mono)
            rowsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
        }
        rowsStack.isHidden = pairs.isEmpty

        contentsLabel.isHidden = !isZipPreview
        if hasSnippet, let previewText {
            snippetTextView.string = previewText
            snippetContainer.isHidden = false
            let lineCount = previewText.split(separator: "\n", omittingEmptySubsequences: false).count
            snippetHeightConstraint.constant = isZipPreview ? min(116, max(42, CGFloat(lineCount * 15 + 16))) : 116
            snippetTextView.sizeToFit()
            // `scrollRangeToVisible` stops at the first glyph, below the text inset, which would hide the top padding.
            snippetScroll.contentView.scroll(to: .zero)
            snippetScroll.reflectScrolledClipView(snippetScroll.contentView)
            snippetContainer.needsLayout = true
            snippetScroll.needsLayout = true
        } else {
            snippetTextView.string = ""
            snippetContainer.isHidden = true
            snippetHeightConstraint.constant = 0
        }
        isHidden = false
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    private func refreshAppearance() {
        FmgrTheme.applyRecessedWell(snippetContainer.layer, cornerRadius: 7, borderWidth: 0.5, appearance: effectiveAppearance)
    }

    private func makeRow(key: String, value: String, color: NSColor, monospaced: Bool) -> NSStackView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 8

        let keyLabel = NSTextField(labelWithString: key)
        keyLabel.font = .systemFont(ofSize: 11, weight: .medium)
        keyLabel.textColor = FmgrTheme.secondaryInk
        keyLabel.alignment = .right
        keyLabel.widthAnchor.constraint(equalToConstant: 72).isActive = true

        let valueLabel = NSTextField(labelWithString: value)
        valueLabel.font = monospaced ? .monospacedSystemFont(ofSize: 11, weight: .regular) : .systemFont(ofSize: 11)
        valueLabel.textColor = color
        valueLabel.isSelectable = true
        valueLabel.lineBreakMode = .byTruncatingTail
        valueLabel.maximumNumberOfLines = 1
        valueLabel.toolTip = value
        valueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        row.addArrangedSubview(keyLabel)
        row.addArrangedSubview(valueLabel)
        return row
    }
}
