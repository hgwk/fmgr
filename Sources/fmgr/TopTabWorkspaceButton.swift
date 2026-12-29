import AppKit
import FmgrCore

/// Chrome profile-style workspace switcher pill pinned to the trailing edge of TopTabStripView.
@MainActor
final class TopTabWorkspaceButton: NSView {
    private let iconView = NSImageView()
    private let badgeLabel = NSTextField(labelWithString: "")
    private let nameLabel = NSTextField(labelWithString: "")
    private let chevronView = NSImageView()
    private var workspaces: [WorkspaceState] = []
    private var activeWorkspaceID: UUID?
    private var isHovered = false
    private var tracking: NSTrackingArea?

    var onSelectWorkspace: ((UUID) -> Void)?
    var onCreateWorkspace: (() -> Void)?
    var onRenameWorkspace: ((UUID, String) -> Void)?
    var onSetWorkspaceBadge: ((UUID, String, String?) -> Void)?
    var onDeleteWorkspace: ((UUID, String) -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func update(workspaces: [WorkspaceState], activeWorkspaceID: UUID) {
        self.workspaces = workspaces
        self.activeWorkspaceID = activeWorkspaceID
        guard let active = workspaces.first(where: { $0.id == activeWorkspaceID }) ?? workspaces.first else { return }

        if let badge = active.displayBadge {
            iconView.isHidden = true
            badgeLabel.isHidden = false
            badgeLabel.stringValue = badge
        } else {
            iconView.isHidden = false
            badgeLabel.isHidden = true
            badgeLabel.stringValue = ""
        }
        nameLabel.stringValue = active.name
        toolTip = "Workspace: \(active.displayTitle) (⌃⌥1–9)"
    }

    private func setup() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)

        iconView.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "Workspace")
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
        iconView.contentTintColor = FmgrTheme.secondaryInk
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)

        badgeLabel.font = .systemFont(ofSize: 12)
        badgeLabel.setContentHuggingPriority(.required, for: .horizontal)
        badgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        nameLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentHuggingPriority(.required, for: .horizontal)
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 128).isActive = true

        chevronView.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)
        chevronView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .semibold)
        chevronView.contentTintColor = FmgrTheme.secondaryInk
        chevronView.setContentHuggingPriority(.required, for: .horizontal)
        chevronView.setContentCompressionResistancePriority(.required, for: .horizontal)

        let stack = NSStackView(views: [iconView, badgeLabel, nameLabel, chevronView])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let appearance = effectiveAppearance
        let fill = isHovered ? FmgrTheme.tabActiveFill : FmgrTheme.wellFill
        layer?.backgroundColor = FmgrTheme.cgColor(fill, for: appearance)
        FmgrTheme.applyHairlineBorder(layer, cornerRadius: 7, color: FmgrTheme.hairline, borderWidth: 0.5, appearance: appearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        guard let current = workspaces.first(where: { $0.id == activeWorkspaceID }) ?? workspaces.first else { return }
        let menu = NSMenu()
        for (idx, ws) in workspaces.enumerated() {
            let prefix = ws.displayBadge.map { "\($0) " } ?? "     "
            let label = idx < 9 ? "\(prefix)\(ws.name)   ⌃⌥\(idx + 1)" : "\(prefix)\(ws.name)"
            let item = MenuActionItem(title: label) { [weak self] in
                self?.onSelectWorkspace?(ws.id)
            }
            item.state = ws.id == current.id ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "New Workspace…", symbol: "plus.square") { [weak self] in self?.onCreateWorkspace?() })
        menu.addItem(MenuActionItem(title: "Rename \"\(current.name)\"…", symbol: "pencil") { [weak self] in self?.onRenameWorkspace?(current.id, current.name) })
        menu.addItem(MenuActionItem(title: "Set Workspace Icon/Emoji…", symbol: "face.smiling") { [weak self] in self?.onSetWorkspaceBadge?(current.id, current.name, current.badge) })
        let deleteItem = MenuActionItem(title: "Delete \"\(current.name)\"", symbol: "trash") { [weak self] in self?.onDeleteWorkspace?(current.id, current.name) }
        deleteItem.isEnabled = workspaces.count > 1
        menu.addItem(deleteItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
    }
}
