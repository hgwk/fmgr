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

/// Transparent row view with rounded selection pills so behind-window glass stays uniform across lists and columns.
@MainActor
final class ClearTableRowView: NSTableRowView {
    override func drawBackground(in dirtyRect: NSRect) {
        // Leave row background transparent so the unified glass layer shows cleanly.
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let pillRect = bounds.insetBy(dx: 4, dy: 1)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6)
        let fill = isEmphasized
            ? NSColor.selectedContentBackgroundColor
            : NSColor.unemphasizedSelectedContentBackgroundColor
        fill.setFill()
        path.fill()
    }
}

@MainActor
final class NameCellView: NSTableCellView {
    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let versionButton = NSButton()
    private let recentDotView = NSView()
    private let bookmarkBadge = BookmarkIndicatorView()
    private let lockBadgeView = NSImageView()
    private let cloudBadgeView = NSImageView()
    private let diffLabel = NSTextField(labelWithString: "")
    private var versionWidthConstraint: NSLayoutConstraint!
    private var versionGapConstraint: NSLayoutConstraint!
    private var dotWidthConstraint: NSLayoutConstraint!
    private var dotGapConstraint: NSLayoutConstraint!
    private var starWidthConstraint: NSLayoutConstraint!
    private var starGapConstraint: NSLayoutConstraint!
    private var lockWidthConstraint: NSLayoutConstraint!
    private var lockGapConstraint: NSLayoutConstraint!
    private var cloudBadgeWidthConstraint: NSLayoutConstraint!
    private var diffWidthConstraint: NSLayoutConstraint!
    var onToggleVersionStack: (() -> Void)?

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        nameField.font = .systemFont(ofSize: 12.5, weight: .regular)
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameField.translatesAutoresizingMaskIntoConstraints = false
        versionButton.isBordered = false
        versionButton.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
        versionButton.contentTintColor = FmgrTheme.accentText
        versionButton.alignment = .center
        versionButton.wantsLayer = true
        versionButton.layer?.cornerRadius = 4
        versionButton.target = self
        versionButton.action = #selector(versionClicked)
        versionButton.isHidden = true
        versionButton.translatesAutoresizingMaskIntoConstraints = false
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
        diffLabel.font = .monospacedSystemFont(ofSize: 11, weight: .semibold)
        diffLabel.alignment = .center
        diffLabel.isHidden = true
        diffLabel.translatesAutoresizingMaskIntoConstraints = false
        versionWidthConstraint = versionButton.widthAnchor.constraint(equalToConstant: 0)
        versionGapConstraint = nameField.trailingAnchor.constraint(equalTo: versionButton.leadingAnchor, constant: 0)
        dotWidthConstraint = recentDotView.widthAnchor.constraint(equalToConstant: 0)
        dotGapConstraint = versionButton.trailingAnchor.constraint(equalTo: recentDotView.leadingAnchor, constant: 0)
        starWidthConstraint = bookmarkBadge.widthAnchor.constraint(equalToConstant: 0)
        starGapConstraint = recentDotView.trailingAnchor.constraint(equalTo: bookmarkBadge.leadingAnchor, constant: 0)
        lockWidthConstraint = lockBadgeView.widthAnchor.constraint(equalToConstant: 0)
        lockGapConstraint = bookmarkBadge.trailingAnchor.constraint(equalTo: lockBadgeView.leadingAnchor, constant: 0)
        cloudBadgeWidthConstraint = cloudBadgeView.widthAnchor.constraint(equalToConstant: 0)
        diffWidthConstraint = diffLabel.widthAnchor.constraint(equalToConstant: 0)
        for sub in [iconView, nameField, versionButton, recentDotView, bookmarkBadge, lockBadgeView, cloudBadgeView, diffLabel] { addSubview(sub) }
        imageView = iconView; textField = nameField
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            versionGapConstraint, nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotGapConstraint, versionButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            versionWidthConstraint, versionButton.heightAnchor.constraint(equalToConstant: 15),
            starGapConstraint, recentDotView.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotWidthConstraint, recentDotView.heightAnchor.constraint(equalToConstant: 5),
            lockGapConstraint, bookmarkBadge.centerYAnchor.constraint(equalTo: centerYAnchor),
            starWidthConstraint, bookmarkBadge.heightAnchor.constraint(equalToConstant: 12),
            lockBadgeView.trailingAnchor.constraint(equalTo: cloudBadgeView.leadingAnchor, constant: -4),
            lockBadgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            lockWidthConstraint, lockBadgeView.heightAnchor.constraint(equalToConstant: 12),
            cloudBadgeView.trailingAnchor.constraint(equalTo: diffLabel.leadingAnchor, constant: -4),
            cloudBadgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            cloudBadgeWidthConstraint, cloudBadgeView.heightAnchor.constraint(equalToConstant: 14),
            diffLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            diffLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            diffWidthConstraint,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { bookmarkBadge.updateBackgroundStyle(backgroundStyle) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        recentDotView.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobalt, for: effectiveAppearance)
        versionButton.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: effectiveAppearance)
        bookmarkBadge.updateBackgroundStyle(backgroundStyle)
    }

    @objc private func versionClicked() { onToggleVersionStack?() }

    func configure(entry: FileEntry, isRecentlyChanged: Bool = false, isOfficeLocked: Bool = false, bookmarkState: BookmarkBadgeState? = nil, diffBadge: DiffBadge? = nil, foldedVersionCount: Int = 0, isVersionStackExpanded: Bool = false) {
        let isLockFile = SidecarAndLockFilter.isOfficeLockFile(name: entry.name)
        iconView.image = IconCache.shared.icon(for: entry, size: 16)
        iconView.alphaValue = isLockFile ? 0.52 : (entry.isHidden ? 0.55 : 1.0)
        nameField.stringValue = entry.name
        nameField.textColor = isLockFile ? .tertiaryLabelColor : (entry.isHidden ? .secondaryLabelColor : .labelColor)
        if foldedVersionCount > 0 {
            let text = "+\(foldedVersionCount)"
            versionButton.title = text
            versionButton.toolTip = "\(foldedVersionCount) older \(foldedVersionCount == 1 ? "version" : "versions") hidden — click to expand"
            versionButton.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: effectiveAppearance)
            versionButton.isHidden = false
            versionWidthConstraint.constant = max(22, CGFloat(text.count * 7 + 8))
            versionGapConstraint.constant = -4
        } else if isVersionStackExpanded {
            versionButton.title = "▾"
            versionButton.toolTip = "Collapse older versions"
            versionButton.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: effectiveAppearance)
            versionButton.isHidden = false
            versionWidthConstraint.constant = 20
            versionGapConstraint.constant = -4
        } else {
            versionButton.title = ""; versionButton.toolTip = nil; versionButton.isHidden = true
            versionWidthConstraint.constant = 0; versionGapConstraint.constant = 0
        }
        recentDotView.isHidden = !isRecentlyChanged
        recentDotView.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobalt, for: effectiveAppearance)
        dotWidthConstraint.constant = isRecentlyChanged ? 5 : 0
        dotGapConstraint.constant = isRecentlyChanged ? -4 : 0
        let bmWidth = bookmarkBadge.configure(state: bookmarkState, backgroundStyle: backgroundStyle)
        starWidthConstraint.constant = bmWidth
        starGapConstraint.constant = bmWidth > 0 ? -4 : 0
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
        if let diffBadge {
            diffLabel.stringValue = diffBadge.symbol
            diffLabel.toolTip = diffBadge.tooltip
            diffLabel.textColor = Self.color(for: diffBadge)
            diffLabel.isHidden = false
            diffWidthConstraint.constant = 13
        } else {
            diffLabel.stringValue = ""
            diffLabel.toolTip = nil
            diffLabel.isHidden = true
            diffWidthConstraint.constant = 0
        }
    }

    static func color(for badge: DiffBadge) -> NSColor {
        switch badge {
        case .identical: return .tertiaryLabelColor
        case .newerHere: return FmgrTheme.cobalt
        case .olderHere: return FmgrTheme.secondaryInk
        case .different, .onlyHere: return .systemOrange
        }
    }
}
