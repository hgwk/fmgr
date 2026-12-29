import AppKit

/// Spacious 34pt flat hairline button hosting a centered icon+label stack so icon and text
/// can never overlap across macOS AppKit versions, with exact 6pt gap and >=10pt side padding.
@MainActor
final class InspectorActionButton: NSButton {
    private let iconView = NSImageView()
    private let labelView = NSTextField(labelWithString: "")

    init(title: String, symbol: String) {
        super.init(frame: .zero)
        super.title = ""
        super.image = nil
        isBordered = false
        wantsLayer = true
        setAccessibilityTitle(title)

        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
        iconView.contentTintColor = .labelColor
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)

        labelView.stringValue = title
        labelView.font = .systemFont(ofSize: 12.5, weight: .medium)
        labelView.textColor = .labelColor
        labelView.lineBreakMode = .byTruncatingTail
        labelView.setContentHuggingPriority(.required, for: .horizontal)
        labelView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let stack = NonInteractiveStack(views: [iconView, labelView])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 34),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let appearance = effectiveAppearance
        layer?.cornerRadius = 8
        let fill = isHighlighted ? FmgrTheme.cobaltSoft : FmgrTheme.tabActiveFill
        layer?.backgroundColor = FmgrTheme.cgColor(fill, for: appearance)
        layer?.borderWidth = 0.5
        layer?.borderColor = FmgrTheme.cgColor(FmgrTheme.hairline, for: appearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

private final class NonInteractiveStack: NSStackView {
    nonisolated override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
