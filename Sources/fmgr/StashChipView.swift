import AppKit
import FmgrCore

@MainActor
final class StashChipView: NSView, NSDraggingSource {
    private let entry: StashEntry
    private let onRemove: () -> Void
    private let iconView = NSImageView()
    private let removeButton = NSButton()

    init(entry: StashEntry, onRemove: @escaping () -> Void) {
        self.entry = entry
        self.onRemove = onRemove
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.borderWidth = 0.5
        toolTip = entry.exists ? entry.path : "Missing: \(entry.path)"
        translatesAutoresizingMaskIntoConstraints = false

        iconView.image = IconCache.shared.icon(forPath: entry.path, size: 14)
        iconView.alphaValue = entry.exists ? 1.0 : 0.45
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = NSTextField(labelWithString: "")
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.maximumNumberOfLines = 1
        if entry.exists {
            nameLabel.stringValue = entry.name
            nameLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
            nameLabel.textColor = .labelColor
        } else {
            nameLabel.attributedStringValue = NSAttributedString(
                string: entry.name,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                    .foregroundColor: Self.missingTextColor,
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                ]
            )
        }
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        removeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Remove \(entry.name) from Stash")
        removeButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8, weight: .semibold)
        removeButton.isBordered = false
        removeButton.contentTintColor = FmgrTheme.secondaryInk
        removeButton.toolTip = "Remove \(entry.name) from Stash"
        removeButton.target = self
        removeButton.action = #selector(removeClicked)
        removeButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(nameLabel)
        addSubview(removeButton)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            widthAnchor.constraint(lessThanOrEqualToConstant: 220),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 14),
            iconView.heightAnchor.constraint(equalToConstant: 14),
            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 5),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameLabel.trailingAnchor.constraint(equalTo: removeButton.leadingAnchor, constant: -4),
            removeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            removeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            removeButton.widthAnchor.constraint(equalToConstant: 14),
            removeButton.heightAnchor.constraint(equalToConstant: 14),
        ])
        refreshAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    private static let missingTextColor = NSColor(name: nil) { @Sendable appearance in
        let match = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
        return (match == .darkAqua || match == .vibrantDark)
            ? NSColor.systemOrange
            : NSColor(hex: 0xB84E00)
    }

    private func refreshAppearance() {
        let app = effectiveAppearance
        layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.tabActiveFill, for: app)
        let border = entry.exists ? FmgrTheme.hairline : Self.missingTextColor.withAlphaComponent(0.45)
        layer?.borderColor = FmgrTheme.cgColor(border, for: app)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.copy, .move] : [.copy]
    }

    override func mouseDragged(with event: NSEvent) {
        guard entry.exists else { return }
        let url = URL(fileURLWithPath: entry.path)
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let icon = IconCache.shared.icon(forPath: entry.path, size: 24)
        item.setDraggingFrame(NSRect(x: 0, y: 0, width: 24, height: 24), contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    @objc private func removeClicked() { onRemove() }
}
