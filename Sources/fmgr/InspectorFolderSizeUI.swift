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

/// Quiet 18pt button that sits on a metadata row and lines its text up with the row's key label.
@MainActor
final class InspectorCalcButton: InspectorSurfaceButton {
    private static let height: CGFloat = 18
    private let labelView = NonInteractiveLabel(labelWithString: "")

    init(title: String) {
        super.init(cornerRadius: 5)
        labelView.font = .systemFont(ofSize: 10.5, weight: .medium)
        labelView.textColor = .labelColor
        labelView.alignment = .center
        labelView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(labelView)
        self.title = title
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            labelView.centerXAnchor.constraint(equalTo: centerXAnchor),
            labelView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    /// Routed to the hosted label; the cell's own title stays empty so text is never drawn twice.
    override var title: String {
        get { labelView.stringValue }
        set {
            labelView.stringValue = newValue
            setAccessibilityTitle(newValue)
            invalidateIntrinsicContentSize()
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: max(44, ceil(labelView.intrinsicContentSize.width) + 16), height: Self.height)
    }

    override var firstBaselineOffsetFromTop: CGFloat {
        (Self.height - labelView.intrinsicContentSize.height) / 2 + labelView.firstBaselineOffsetFromTop
    }

    override var lastBaselineOffsetFromBottom: CGFloat {
        (Self.height - labelView.intrinsicContentSize.height) / 2 + labelView.lastBaselineOffsetFromBottom
    }
}

private final class NonInteractiveLabel: NSTextField {
    nonisolated override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
