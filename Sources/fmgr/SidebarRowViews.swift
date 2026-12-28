import AppKit
import FmgrCore

@MainActor
final class SidebarActionRowView: NSTableCellView {
    private let disclosureButton = NSButton()
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let addButton = NSButton()
    private let markDot = NSView()
    private let markTag: String?
    private let markColor: String?
    private var onAdd: (() -> Void)?
    private var onToggleCollapse: (() -> Void)?

    init(
        title: String,
        symbol: String,
        tooltip: String,
        isHeader: Bool = false,
        isCurrent: Bool = false,
        symbolTint: NSColor? = nil,
        depth: Int = 0,
        hasChildren: Bool = false,
        isCollapsed: Bool = false,
        markTag: String? = nil,
        markColor: String? = nil,
        addTooltip: String? = nil,
        onAdd: (() -> Void)? = nil,
        onToggleCollapse: (() -> Void)? = nil
    ) {
        self.markTag = BookmarkMark.normalizeTag(markTag)
        self.markColor = markColor
        self.onAdd = onAdd
        self.onToggleCollapse = onToggleCollapse
        super.init(frame: .zero)
        toolTip = tooltip
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: isHeader ? 10 : 11, weight: .medium)
        iconView.contentTintColor = symbolTint ?? (isCurrent ? FmgrTheme.cobalt : FmgrTheme.secondaryInk)
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        label.stringValue = title
        label.font = .systemFont(ofSize: isHeader ? 10.5 : 12, weight: isHeader ? .semibold : (isCurrent ? .semibold : .regular))
        label.textColor = isHeader ? .tertiaryLabelColor : (isCurrent ? .labelColor : FmgrTheme.secondaryInk)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false

        if isHeader {
            addSubview(label)
            var constraints = [
                label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
                label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            ]
            if onAdd != nil {
                addButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: addTooltip ?? "Add Section")
                addButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold)
                addButton.isBordered = false
                addButton.contentTintColor = FmgrTheme.secondaryInk
                addButton.toolTip = addTooltip
                addButton.target = self
                addButton.action = #selector(addClicked)
                addButton.translatesAutoresizingMaskIntoConstraints = false
                addSubview(addButton)
                constraints.append(contentsOf: [
                    addButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
                    addButton.centerYAnchor.constraint(equalTo: label.centerYAnchor),
                    addButton.widthAnchor.constraint(equalToConstant: 18),
                    addButton.heightAnchor.constraint(equalToConstant: 18),
                ])
            } else if onToggleCollapse != nil {
                disclosureButton.image = NSImage(
                    systemSymbolName: isCollapsed ? "chevron.right" : "chevron.down",
                    accessibilityDescription: isCollapsed ? "Expand" : "Collapse"
                )
                disclosureButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .semibold)
                disclosureButton.isBordered = false
                disclosureButton.contentTintColor = FmgrTheme.secondaryInk
                disclosureButton.target = self
                disclosureButton.action = #selector(disclosureClicked)
                disclosureButton.translatesAutoresizingMaskIntoConstraints = false
                addSubview(disclosureButton)
                constraints.append(contentsOf: [
                    disclosureButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
                    disclosureButton.centerYAnchor.constraint(equalTo: label.centerYAnchor),
                    disclosureButton.widthAnchor.constraint(equalToConstant: 18),
                    disclosureButton.heightAnchor.constraint(equalToConstant: 18),
                ])
            }
            NSLayoutConstraint.activate(constraints)
        } else {
            let indent = CGFloat(min(depth, 4)) * 14
            addSubview(iconView)
            addSubview(label)
            var constraints = [
                iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 23 + indent),
                iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
                iconView.widthAnchor.constraint(equalToConstant: 15),
                label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
                label.centerYAnchor.constraint(equalTo: centerYAnchor),
            ]
            if let tag = self.markTag {
                markDot.wantsLayer = true
                markDot.layer?.cornerRadius = 3
                markDot.toolTip = tag.capitalized
                markDot.setAccessibilityElement(true)
                markDot.setAccessibilityRole(.image)
                markDot.setAccessibilityLabel("Mark: \(tag)")
                markDot.translatesAutoresizingMaskIntoConstraints = false
                addSubview(markDot)
                constraints.append(contentsOf: [
                    markDot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
                    markDot.centerYAnchor.constraint(equalTo: centerYAnchor),
                    markDot.widthAnchor.constraint(equalToConstant: 6),
                    markDot.heightAnchor.constraint(equalToConstant: 6),
                    label.trailingAnchor.constraint(equalTo: markDot.leadingAnchor, constant: -8),
                ])
                refreshMarkDot()
            } else {
                constraints.append(label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10))
            }
            if hasChildren {
                disclosureButton.image = NSImage(
                    systemSymbolName: isCollapsed ? "chevron.right" : "chevron.down",
                    accessibilityDescription: isCollapsed ? "Expand" : "Collapse"
                )
                disclosureButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .semibold)
                disclosureButton.isBordered = false
                disclosureButton.contentTintColor = FmgrTheme.secondaryInk
                disclosureButton.target = self
                disclosureButton.action = #selector(disclosureClicked)
                disclosureButton.translatesAutoresizingMaskIntoConstraints = false
                addSubview(disclosureButton)
                constraints.append(contentsOf: [
                    disclosureButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10 + indent),
                    disclosureButton.centerYAnchor.constraint(equalTo: centerYAnchor),
                    disclosureButton.widthAnchor.constraint(equalToConstant: 12),
                    disclosureButton.heightAnchor.constraint(equalToConstant: 18),
                ])
            }
            NSLayoutConstraint.activate(constraints)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshMarkDot()
    }

    private func refreshMarkDot() {
        guard let tag = markTag else { return }
        let color = markColor.map(BookmarkBadgeSupport.color(forResolved:)) ?? BookmarkBadgeSupport.markColor(for: tag)
        markDot.layer?.backgroundColor = FmgrTheme.cgColor(color, for: effectiveAppearance)
    }

    @objc private func addClicked() { onAdd?() }
    @objc private func disclosureClicked() { onToggleCollapse?() }
}

/// Compact 1-level named bookmark section header with a subtle hairline divider above it.
@MainActor
final class SidebarSectionHeaderView: NSTableCellView {
    init(title: String) {
        super.init(frame: .zero)
        let hairline = FmgrTheme.hairlineView(horizontal: true)
        let label = NSTextField(labelWithString: title.uppercased())
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.textColor = .tertiaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(hairline)
        addSubview(label)
        NSLayoutConstraint.activate([
            hairline.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            hairline.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            hairline.topAnchor.constraint(equalTo: topAnchor, constant: 4),

            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }
}

/// Transparent table row view drawing an inset rounded translucent pill when selected,
/// avoiding opaque `.sourceList` backing inside the frosted floating sidebar card.
@MainActor
final class SidebarRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let pillRect = bounds.insetBy(dx: 6, dy: 1)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: 7, yRadius: 7)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            FmgrTheme.sidebarSelectionFill.setFill()
            path.fill()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func drawBackground(in dirtyRect: NSRect) {
        // Keep row background transparent so the floating frosted glass shows through.
    }

    override var isEmphasized: Bool {
        get { false }
        set {}
    }
}
