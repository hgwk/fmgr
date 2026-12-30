import AppKit

/// Shared neutral surface for Inspector buttons: hairline edge, faint top lip, and hover/pressed/disabled states.
/// Content is hosted in non-interactive subviews, so the button cell never draws a title of its own.
@MainActor
class InspectorSurfaceButton: NSButton {
    private let radius: CGFloat
    private let lipLayer = CAGradientLayer()
    private var hoverArea: NSTrackingArea?
    private var isHovered = false {
        didSet { if isHovered != oldValue { needsDisplay = true } }
    }

    init(cornerRadius: CGFloat) {
        radius = cornerRadius
        super.init(frame: .zero)
        super.title = ""
        super.image = nil
        isBordered = false
        wantsLayer = true
        lipLayer.startPoint = CGPoint(x: 0, y: 0.5)
        lipLayer.endPoint = CGPoint(x: 1, y: 0.5)
        lipLayer.locations = [0, 0.12, 0.88, 1]
        lipLayer.actions = ["bounds": NSNull(), "position": NSNull(), "colors": NSNull(), "hidden": NSNull()]
        layer?.addSublayer(lipLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override var isEnabled: Bool {
        didSet {
            if !isEnabled { isHovered = false }
            needsDisplay = true
        }
    }

    override var isHighlighted: Bool {
        didSet { needsDisplay = true }
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        let appearance = effectiveAppearance
        let isPressed = isEnabled && isHighlighted
        let fill: NSColor
        if isPressed {
            fill = FmgrTheme.controlPressedFill
        } else if isHovered {
            fill = FmgrTheme.controlHoverFill
        } else {
            fill = isEnabled ? FmgrTheme.controlFill : FmgrTheme.controlDisabledFill
        }
        layer.cornerRadius = radius
        layer.backgroundColor = FmgrTheme.cgColor(fill, for: appearance)
        layer.borderWidth = 0.5
        let border = isHovered || isPressed ? FmgrTheme.hairlineStrong : FmgrTheme.controlBorder
        let borderColor = FmgrTheme.cgColor(border, for: appearance)
        layer.borderColor = isEnabled ? borderColor : borderColor.copy(alpha: borderColor.alpha * 0.55)

        let lip = FmgrTheme.cgColor(FmgrTheme.controlLip, for: appearance)
        let clear = lip.copy(alpha: 0) ?? lip
        lipLayer.colors = [clear, lip, lip, clear]
        lipLayer.isHidden = isPressed || !isEnabled
        for content in subviews { content.alphaValue = isEnabled ? 1 : 0.55 }
    }

    override func layout() {
        super.layout()
        let y = isFlipped ? 0.5 : bounds.height - 1
        lipLayer.frame = CGRect(x: radius, y: y, width: max(0, bounds.width - radius * 2), height: 0.5)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = isEnabled }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    // Hiding, detaching, or losing key status can skip `mouseExited`, so hover is cleared explicitly.
    override func viewDidHide() {
        super.viewDidHide()
        isHovered = false
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        isHovered = false
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        guard let newWindow else { return }
        center.addObserver(
            self, selector: #selector(windowDidResignKey), name: NSWindow.didResignKeyNotification, object: newWindow
        )
    }

    @objc private func windowDidResignKey() { isHovered = false }
}

/// Spacious 34pt flat hairline button hosting a centered icon+label stack so icon and text
/// can never overlap across macOS AppKit versions, with exact 6pt gap and >=10pt side padding.
@MainActor
final class InspectorActionButton: InspectorSurfaceButton {
    private let iconView = NSImageView()
    private let labelView = NSTextField(labelWithString: "")

    init(title: String, symbol: String) {
        super.init(cornerRadius: 8)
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
}

private final class NonInteractiveStack: NSStackView {
    nonisolated override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
