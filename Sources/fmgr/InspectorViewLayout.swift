import AppKit

extension InspectorView {
    func rebuildRows(_ items: [(key: String, value: String, tooltip: String?)], insertFolderSizeAfterItems: Bool = false) {
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        var insertedSize = false
        for item in items {
            rowsStack.addArrangedSubview(makeRow(key: item.key, value: item.value, tooltip: item.tooltip))
            if insertFolderSizeAfterItems && item.key == "Items" {
                let sizeRow = makeFolderSizeRow()
                rowsStack.addArrangedSubview(sizeRow)
                sizeRow.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
                insertedSize = true
            }
        }
        if insertFolderSizeAfterItems && !insertedSize {
            let sizeRow = makeFolderSizeRow()
            rowsStack.insertArrangedSubview(sizeRow, at: 0)
            sizeRow.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
        }
    }

    private func setupGitRow() {
        let keyLabel = NSTextField(labelWithString: "Git")
        keyLabel.font = .systemFont(ofSize: 11, weight: .medium)
        keyLabel.textColor = FmgrTheme.secondaryInk
        keyLabel.alignment = .right
        keyLabel.widthAnchor.constraint(equalToConstant: 72).isActive = true
        gitValueLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        gitValueLabel.isSelectable = true
        gitValueLabel.lineBreakMode = .byTruncatingTail
        gitValueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        gitStatusButton.target = self; gitStatusButton.action = #selector(checkGitStatusClicked)
        gitStatusButton.toolTip = "Run git status (content filters configured by this repository may run)"
        gitValueStack.setViews([gitValueLabel, gitStatusButton], in: .leading)
        gitValueStack.orientation = .vertical; gitValueStack.alignment = .leading; gitValueStack.spacing = 4
        gitRow.orientation = .horizontal; gitRow.alignment = .firstBaseline; gitRow.spacing = 8
        gitRow.setViews([keyLabel, gitValueStack], in: .leading)
        gitRow.isHidden = true
        gitCheckButtonWidth = gitStatusButton.intrinsicContentSize.width
    }

    /// Puts the status button beside the branch when the whole branch name fits, otherwise on a second line.
    func updateGitRowLayout() {
        guard bounds.width > 0 else { return }
        // Panel insets (14) + content insets (28) + key column (72) + key gap (8).
        let available = bounds.width - 122
        // Measured with the resting title, so the row never reflows when a check starts.
        let needed = gitValueLabel.intrinsicContentSize.width + 8 + gitCheckButtonWidth
        let orientation: NSUserInterfaceLayoutOrientation = needed <= available ? .horizontal : .vertical
        guard gitValueStack.orientation != orientation else { return }
        gitValueStack.orientation = orientation
        gitValueStack.alignment = orientation == .horizontal ? .firstBaseline : .leading
        gitValueStack.spacing = orientation == .horizontal ? 8 : 4
        // A horizontal stack does not expose its text baseline, so one-line rows line up by center instead.
        gitRow.alignment = orientation == .horizontal ? .centerY : .firstBaseline
    }

    func makeRow(key: String, value: String, tooltip: String?) -> NSView {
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

    func setupLayout() {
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
        kindLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        setupGitRow()
        let headerSep = FmgrTheme.hairlineView(horizontal: true)

        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 6
        rowsStack.translatesAutoresizingMaskIntoConstraints = false

        let contentStack = NSStackView(views: [previewContainer, nameLabel, kindLabel, headerSep, rowsStack, tagsRow, gitRow, richInfoView])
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

        previewWidthConstraint = previewContainer.widthAnchor.constraint(equalToConstant: 112)
        previewHeightConstraint = previewContainer.heightAnchor.constraint(equalToConstant: 112)
        previewImageInsets = [
            previewImageView.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor, constant: 12),
            previewImageView.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor, constant: -12),
            previewImageView.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 12),
            previewImageView.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor, constant: -12),
        ]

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

            previewWidthConstraint,
            previewHeightConstraint,
            previewImageInsets[0],
            previewImageInsets[1],
            previewImageInsets[2],
            previewImageInsets[3],

            nameLabel.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),
            kindLabel.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),
            headerSep.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),
            rowsStack.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),
            tagsRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),
            gitRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -28),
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
}

@MainActor
final class InspectorDocView: NSView {
    nonisolated override var isFlipped: Bool { true }
}
