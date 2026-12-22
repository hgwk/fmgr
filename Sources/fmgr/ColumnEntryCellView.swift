import AppKit
import FmgrCore

@MainActor
final class ColumnEntryCellView: NSTableCellView {
    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let recentDotView = NSView()
    private let trailingBadgeView = NSImageView()
    private var dotWidthConstraint: NSLayoutConstraint!
    private var dotGapConstraint: NSLayoutConstraint!
    private var trailingWidthConstraint: NSLayoutConstraint!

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

        recentDotView.wantsLayer = true
        recentDotView.layer?.cornerRadius = 2.5
        recentDotView.toolTip = "Changed recently"
        recentDotView.isHidden = true
        recentDotView.translatesAutoresizingMaskIntoConstraints = false
        dotWidthConstraint = recentDotView.widthAnchor.constraint(equalToConstant: 0)
        dotGapConstraint = nameField.trailingAnchor.constraint(equalTo: recentDotView.leadingAnchor, constant: 0)

        trailingBadgeView.imageScaling = .scaleProportionallyDown
        trailingBadgeView.setContentHuggingPriority(.required, for: .horizontal)
        trailingBadgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        trailingBadgeView.translatesAutoresizingMaskIntoConstraints = false
        trailingWidthConstraint = trailingBadgeView.widthAnchor.constraint(equalToConstant: 10)

        addSubview(iconView)
        addSubview(nameField)
        addSubview(recentDotView)
        addSubview(trailingBadgeView)
        imageView = iconView
        textField = nameField

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
            nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotGapConstraint,

            recentDotView.trailingAnchor.constraint(equalTo: trailingBadgeView.leadingAnchor, constant: -4),
            recentDotView.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotWidthConstraint,
            recentDotView.heightAnchor.constraint(equalToConstant: 5),

            trailingBadgeView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            trailingBadgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailingWidthConstraint,
            trailingBadgeView.heightAnchor.constraint(equalToConstant: 14),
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

    func configure(entry: FileEntry, isRecentlyChanged: Bool = false) {
        iconView.image = IconCache.shared.icon(for: entry, size: 16)
        iconView.alphaValue = entry.isHidden ? 0.55 : 1.0
        nameField.stringValue = entry.name
        nameField.textColor = entry.isHidden ? .secondaryLabelColor : .labelColor
        recentDotView.isHidden = !isRecentlyChanged
        recentDotView.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobalt, for: effectiveAppearance)
        dotWidthConstraint.constant = isRecentlyChanged ? 5 : 0
        dotGapConstraint.constant = isRecentlyChanged ? -4 : 0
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
    }
}
