import AppKit

extension InspectorView {
    func makeFolderSizeRow() -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 8

        let keyLabel = NSTextField(labelWithString: "Size")
        keyLabel.font = .systemFont(ofSize: 11, weight: .medium)
        keyLabel.textColor = FmgrTheme.secondaryInk
        keyLabel.alignment = .right
        keyLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        keyLabel.translatesAutoresizingMaskIntoConstraints = false
        keyLabel.widthAnchor.constraint(equalToConstant: 72).isActive = true

        folderSizeButton.target = self
        folderSizeButton.action = #selector(calculateFolderSizeClicked)
        folderSizeButton.toolTip = "Calculate recursive size of local files in this folder"
        folderSizeButton.refreshAppearance()

        folderSizeValueLabel.font = FmgrTheme.monoDigit(size: 11)
        folderSizeValueLabel.textColor = .labelColor
        folderSizeValueLabel.isSelectable = true
        folderSizeValueLabel.lineBreakMode = .byTruncatingTail
        folderSizeValueLabel.maximumNumberOfLines = 1
        folderSizeValueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        folderSizeNoteLabel.font = .systemFont(ofSize: 10, weight: .regular)
        folderSizeNoteLabel.textColor = FmgrTheme.secondaryInk
        folderSizeNoteLabel.lineBreakMode = .byTruncatingTail
        folderSizeNoteLabel.maximumNumberOfLines = 1
        folderSizeNoteLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let valueStack = NSStackView(views: [folderSizeButton, folderSizeValueLabel, folderSizeNoteLabel])
        valueStack.orientation = .vertical
        valueStack.alignment = .leading
        valueStack.spacing = 2
        valueStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        row.addArrangedSubview(keyLabel)
        row.addArrangedSubview(valueStack)
        applyFolderSizeState()
        return row
    }
}

@MainActor
final class InspectorCalcButton: NSButton {
    init(title: String) {
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        wantsLayer = true
        font = .systemFont(ofSize: 10.5, weight: .medium)
        alignment = .center
        setButtonType(.momentaryPushIn)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        heightAnchor.constraint(equalToConstant: 20).isActive = true
        widthAnchor.constraint(greaterThanOrEqualToConstant: 68).isActive = true
        refreshAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override var intrinsicContentSize: NSSize {
        let base = super.intrinsicContentSize
        return NSSize(width: max(68, base.width + 16), height: 20)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    func refreshAppearance() {
        contentTintColor = FmgrTheme.accentText
        layer?.cornerRadius = 5
        layer?.borderWidth = 0.5
        layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: effectiveAppearance)
        layer?.borderColor = FmgrTheme.cgColor(FmgrTheme.cobalt.withAlphaComponent(0.35), for: effectiveAppearance)
    }
}
