import AppKit
import FmgrCore

/// `Tags` metadata row: a dot and a name for each Finder tag, wrapping onto more lines when needed.
@MainActor
final class InspectorTagsRow: NSStackView {
    private let pills = InspectorTagPillsView()

    init() {
        super.init(frame: .zero)
        let keyLabel = NSTextField(labelWithString: "Tags")
        keyLabel.font = .systemFont(ofSize: 11, weight: .medium)
        keyLabel.textColor = FmgrTheme.secondaryInk
        keyLabel.alignment = .right
        keyLabel.widthAnchor.constraint(equalToConstant: 72).isActive = true
        orientation = .horizontal
        alignment = .top
        spacing = 8
        setViews([keyLabel, pills], in: .leading)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func show(_ tags: [FinderTag]) {
        isHidden = tags.isEmpty
        pills.show(tags)
    }
}

@MainActor
private final class InspectorTagPillsView: NSView {
    private static let pillHeight: CGFloat = 16
    private static let gap: CGFloat = 4
    private var heightConstraint: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        heightConstraint = heightAnchor.constraint(equalToConstant: Self.pillHeight)
        heightConstraint.isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    nonisolated override var isFlipped: Bool { true }

    func show(_ tags: [FinderTag]) {
        subviews.forEach { $0.removeFromSuperview() }
        for tag in tags { addSubview(InspectorTagPill(tag: tag)) }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        var origin = NSPoint.zero
        for pill in subviews {
            let width = min(pill.fittingSize.width, bounds.width)
            if origin.x > 0, origin.x + width > bounds.width {
                origin = NSPoint(x: 0, y: origin.y + Self.pillHeight + Self.gap)
            }
            pill.frame = NSRect(origin: origin, size: NSSize(width: width, height: Self.pillHeight))
            origin.x += width + Self.gap
        }
        let height = origin.y + Self.pillHeight
        if heightConstraint.constant != height { heightConstraint.constant = height }
    }
}

@MainActor
private final class InspectorTagPill: NSView {
    init(tag: FinderTag) {
        super.init(frame: .zero)
        wantsLayer = true
        toolTip = tag.name
        let dot = FinderTagDotsView()
        dot.configure(tags: [tag])
        dot.setAccessibilityElement(false)
        let label = NSTextField(labelWithString: tag.name)
        label.font = .systemFont(ofSize: 10.5)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dot)
        addSubview(label)
        let trailing = label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6)
        trailing.priority = .defaultHigh
        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 4),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailing,
        ])
        updateWell()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateWell()
    }

    private func updateWell() {
        FmgrTheme.applyRecessedWell(layer, cornerRadius: 5, borderWidth: 0.5, appearance: effectiveAppearance)
    }
}
