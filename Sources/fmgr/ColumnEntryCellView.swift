import AppKit
import FmgrCore

@MainActor
final class ColumnEntryCellView: NSTableCellView {
    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let tagDots = FinderTagDotsView()
    private let versionButton = NSButton()
    private let recentDotView = NSView()
    private let bookmarkBadge = BookmarkIndicatorView()
    private let lockBadgeView = NSImageView()
    private let trailingBadgeView = NSImageView()
    private let diffLabel = NSTextField(labelWithString: "")
    private var tagGapConstraint: NSLayoutConstraint!
    private var versionWidthConstraint: NSLayoutConstraint!
    private var versionGapConstraint: NSLayoutConstraint!
    private var dotWidthConstraint: NSLayoutConstraint!
    private var dotGapConstraint: NSLayoutConstraint!
    private var starWidthConstraint: NSLayoutConstraint!
    private var starGapConstraint: NSLayoutConstraint!
    private var lockWidthConstraint: NSLayoutConstraint!
    private var lockGapConstraint: NSLayoutConstraint!
    private var trailingWidthConstraint: NSLayoutConstraint!
    private var diffWidthConstraint: NSLayoutConstraint!
    var onToggleVersionStack: (() -> Void)?

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        nameField.font = .systemFont(ofSize: 12.5)
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.maximumNumberOfLines = 1
        nameField.setContentHuggingPriority(.defaultLow, for: .horizontal)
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
        versionWidthConstraint = versionButton.widthAnchor.constraint(equalToConstant: 0)
        tagGapConstraint = nameField.trailingAnchor.constraint(equalTo: tagDots.leadingAnchor, constant: 0)
        versionGapConstraint = tagDots.trailingAnchor.constraint(equalTo: versionButton.leadingAnchor, constant: 0)
        dotWidthConstraint = recentDotView.widthAnchor.constraint(equalToConstant: 0)
        dotGapConstraint = versionButton.trailingAnchor.constraint(equalTo: recentDotView.leadingAnchor, constant: 0)
        starWidthConstraint = bookmarkBadge.widthAnchor.constraint(equalToConstant: 0)
        starGapConstraint = recentDotView.trailingAnchor.constraint(equalTo: bookmarkBadge.leadingAnchor, constant: 0)
        lockBadgeView.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Open in Office")
        lockBadgeView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold)
        lockBadgeView.contentTintColor = .systemOrange
        lockBadgeView.toolTip = "Open in Office (lock file present)"
        lockBadgeView.setContentHuggingPriority(.required, for: .horizontal)
        lockBadgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        lockBadgeView.isHidden = true
        lockBadgeView.translatesAutoresizingMaskIntoConstraints = false
        lockWidthConstraint = lockBadgeView.widthAnchor.constraint(equalToConstant: 0)
        lockGapConstraint = bookmarkBadge.trailingAnchor.constraint(equalTo: lockBadgeView.leadingAnchor, constant: 0)
        trailingBadgeView.imageScaling = .scaleProportionallyDown
        trailingBadgeView.setContentHuggingPriority(.required, for: .horizontal)
        trailingBadgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        trailingBadgeView.translatesAutoresizingMaskIntoConstraints = false
        trailingWidthConstraint = trailingBadgeView.widthAnchor.constraint(equalToConstant: 10)
        diffLabel.font = .monospacedSystemFont(ofSize: 11, weight: .semibold)
        diffLabel.alignment = .center
        diffLabel.isHidden = true
        diffLabel.translatesAutoresizingMaskIntoConstraints = false
        diffWidthConstraint = diffLabel.widthAnchor.constraint(equalToConstant: 0)
        for sub in [iconView, nameField, tagDots, versionButton, recentDotView, bookmarkBadge, lockBadgeView, trailingBadgeView, diffLabel] { addSubview(sub) }
        imageView = iconView; textField = nameField
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
            nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
            tagGapConstraint, tagDots.centerYAnchor.constraint(equalTo: centerYAnchor),
            versionGapConstraint, dotGapConstraint, starGapConstraint, lockGapConstraint,
            versionButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            versionWidthConstraint, versionButton.heightAnchor.constraint(equalToConstant: 15),
            recentDotView.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotWidthConstraint, recentDotView.heightAnchor.constraint(equalToConstant: 5),
            bookmarkBadge.centerYAnchor.constraint(equalTo: centerYAnchor),
            starWidthConstraint, bookmarkBadge.heightAnchor.constraint(equalToConstant: 12),
            lockBadgeView.trailingAnchor.constraint(equalTo: trailingBadgeView.leadingAnchor, constant: -4),
            lockBadgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            lockWidthConstraint, lockBadgeView.heightAnchor.constraint(equalToConstant: 12),
            trailingBadgeView.trailingAnchor.constraint(equalTo: diffLabel.leadingAnchor, constant: -4),
            trailingBadgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailingWidthConstraint, trailingBadgeView.heightAnchor.constraint(equalToConstant: 14),
            diffLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            diffLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            diffWidthConstraint,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            bookmarkBadge.updateBackgroundStyle(backgroundStyle)
            tagDots.isOnSelection = backgroundStyle == .emphasized
        }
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
        tagDots.configure(tags: entry.tags)
        tagGapConstraint.constant = entry.tags.isEmpty ? 0 : -5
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
        if entry.isTraversableDirectory {
            trailingBadgeView.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
            trailingBadgeView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .semibold)
            trailingBadgeView.contentTintColor = .tertiaryLabelColor
            trailingBadgeView.toolTip = nil
            trailingBadgeView.isHidden = false
            trailingWidthConstraint.constant = 10
        } else if entry.cloudStatus == .cloudOnly {
            trailingBadgeView.image = NSImage(systemSymbolName: "icloud.and.arrow.down", accessibilityDescription: "Cloud only")
            trailingBadgeView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
            trailingBadgeView.contentTintColor = FmgrTheme.secondaryInk
            trailingBadgeView.toolTip = "Cloud only — download to open offline"
            trailingBadgeView.isHidden = false
            trailingWidthConstraint.constant = 14
        } else if entry.cloudStatus == .downloading {
            trailingBadgeView.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: "Downloading")
            trailingBadgeView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
            trailingBadgeView.contentTintColor = FmgrTheme.cobalt
            trailingBadgeView.toolTip = "Downloading…"
            trailingBadgeView.isHidden = false
            trailingWidthConstraint.constant = 14
        } else {
            trailingBadgeView.image = nil
            trailingBadgeView.toolTip = nil
            trailingBadgeView.isHidden = true
            trailingWidthConstraint.constant = 0
        }
        if let diffBadge {
            diffLabel.stringValue = diffBadge.symbol
            diffLabel.toolTip = diffBadge.tooltip
            diffLabel.textColor = NameCellView.color(for: diffBadge)
            diffLabel.isHidden = false
            diffWidthConstraint.constant = 13
        } else {
            diffLabel.stringValue = ""
            diffLabel.toolTip = nil
            diffLabel.isHidden = true
            diffWidthConstraint.constant = 0
        }
    }
}
