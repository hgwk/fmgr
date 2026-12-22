import AppKit
import FmgrCore

@MainActor
final class FileTableView: NSTableView {
    var onActivatePane: (() -> Void)?
    var onKeyAction: ((NSEvent) -> Bool)?
    var onEmptyAreaClick: (() -> Void)?
    var menuProvider: ((NSEvent) -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?(event) ?? super.menu(for: event)
    }

    override func mouseDown(with event: NSEvent) {
        onActivatePane?()
        let clickedRow = row(at: convert(event.locationInWindow, from: nil))
        let mods = event.modifierFlags.intersection([.shift, .command])
        super.mouseDown(with: event)
        if clickedRow < 0 && mods.isEmpty {
            deselectAll(nil)
            onEmptyAreaClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onActivatePane?()
        super.rightMouseDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onActivatePane?() }
        return accepted
    }

    override func keyDown(with event: NSEvent) {
        if onKeyAction?(event) == true { return }
        super.keyDown(with: event)
    }
}

/// Completely transparent unselected row view so behind-window glass stays uniform across lists and columns.
@MainActor
final class ClearTableRowView: NSTableRowView {
    override func drawBackground(in dirtyRect: NSRect) {
        // Leave row background transparent so the unified glass layer shows cleanly.
    }
}

@MainActor
final class NameCellView: NSTableCellView {
    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let recentDotView = NSView()
    private let lockBadgeView = NSImageView()
    private let cloudBadgeView = NSImageView()
    private var dotWidthConstraint: NSLayoutConstraint!
    private var dotGapConstraint: NSLayoutConstraint!
    private var lockWidthConstraint: NSLayoutConstraint!
    private var lockGapConstraint: NSLayoutConstraint!
    private var cloudBadgeWidthConstraint: NSLayoutConstraint!

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        nameField.font = .systemFont(ofSize: 12.5, weight: .regular)
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameField.translatesAutoresizingMaskIntoConstraints = false
        recentDotView.wantsLayer = true
        recentDotView.layer?.cornerRadius = 2.5
        recentDotView.toolTip = "Changed recently"
        recentDotView.isHidden = true
        recentDotView.translatesAutoresizingMaskIntoConstraints = false
        lockBadgeView.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Open in Office")
        lockBadgeView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold)
        lockBadgeView.contentTintColor = .systemOrange
        lockBadgeView.toolTip = "Open in Office (lock file present)"
        lockBadgeView.setContentHuggingPriority(.required, for: .horizontal)
        lockBadgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        lockBadgeView.isHidden = true
        lockBadgeView.translatesAutoresizingMaskIntoConstraints = false
        cloudBadgeView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
        cloudBadgeView.imageScaling = .scaleProportionallyDown
        cloudBadgeView.setContentHuggingPriority(.required, for: .horizontal)
        cloudBadgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        cloudBadgeView.isHidden = true
        cloudBadgeView.translatesAutoresizingMaskIntoConstraints = false
        dotWidthConstraint = recentDotView.widthAnchor.constraint(equalToConstant: 0)
        dotGapConstraint = nameField.trailingAnchor.constraint(equalTo: recentDotView.leadingAnchor, constant: 0)
        lockWidthConstraint = lockBadgeView.widthAnchor.constraint(equalToConstant: 0)
        lockGapConstraint = recentDotView.trailingAnchor.constraint(equalTo: lockBadgeView.leadingAnchor, constant: 0)
        cloudBadgeWidthConstraint = cloudBadgeView.widthAnchor.constraint(equalToConstant: 0)
        for sub in [iconView, nameField, recentDotView, lockBadgeView, cloudBadgeView] { addSubview(sub) }
        imageView = iconView; textField = nameField
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            dotGapConstraint, nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
            lockGapConstraint, recentDotView.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotWidthConstraint, recentDotView.heightAnchor.constraint(equalToConstant: 5),
            lockBadgeView.trailingAnchor.constraint(equalTo: cloudBadgeView.leadingAnchor, constant: -4),
            lockBadgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            lockWidthConstraint, lockBadgeView.heightAnchor.constraint(equalToConstant: 12),
            cloudBadgeView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            cloudBadgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            cloudBadgeWidthConstraint, cloudBadgeView.heightAnchor.constraint(equalToConstant: 14),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        recentDotView.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobalt, for: effectiveAppearance)
    }

    func configure(entry: FileEntry, isRecentlyChanged: Bool = false, isOfficeLocked: Bool = false) {
        let isLockFile = SidecarAndLockFilter.isOfficeLockFile(name: entry.name)
        iconView.image = IconCache.shared.icon(for: entry, size: 16)
        iconView.alphaValue = isLockFile ? 0.52 : (entry.isHidden ? 0.55 : 1.0)
        nameField.stringValue = entry.name
        nameField.textColor = isLockFile ? .tertiaryLabelColor : (entry.isHidden ? .secondaryLabelColor : .labelColor)
        recentDotView.isHidden = !isRecentlyChanged
        recentDotView.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobalt, for: effectiveAppearance)
        dotWidthConstraint.constant = isRecentlyChanged ? 5 : 0
        dotGapConstraint.constant = isRecentlyChanged ? -4 : 0
        lockBadgeView.isHidden = !isOfficeLocked
        lockWidthConstraint.constant = isOfficeLocked ? 12 : 0
        lockGapConstraint.constant = isOfficeLocked ? -4 : 0
        switch entry.cloudStatus {
        case .cloudOnly:
            cloudBadgeView.image = NSImage(systemSymbolName: "icloud.and.arrow.down", accessibilityDescription: "Cloud only")
            cloudBadgeView.contentTintColor = FmgrTheme.secondaryInk
            cloudBadgeView.toolTip = "Cloud only — download to open offline"
            cloudBadgeView.isHidden = false
            cloudBadgeWidthConstraint.constant = 14
        case .downloading:
            cloudBadgeView.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: "Downloading")
            cloudBadgeView.contentTintColor = FmgrTheme.cobalt
            cloudBadgeView.toolTip = "Downloading…"
            cloudBadgeView.isHidden = false
            cloudBadgeWidthConstraint.constant = 14
        case .local, .downloaded:
            cloudBadgeView.image = nil
            cloudBadgeView.toolTip = nil
            cloudBadgeView.isHidden = true
            cloudBadgeWidthConstraint.constant = 0
        }
    }
}
