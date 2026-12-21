import AppKit
import FmgrCore

@MainActor
final class ColumnEntryCellView: NSTableCellView {
    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let arrowView = NSImageView()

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

        arrowView.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        arrowView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .semibold)
        arrowView.imageScaling = .scaleProportionallyDown
        arrowView.contentTintColor = .tertiaryLabelColor
        arrowView.setContentHuggingPriority(.required, for: .horizontal)
        arrowView.setContentCompressionResistancePriority(.required, for: .horizontal)
        arrowView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(nameField)
        addSubview(arrowView)
        imageView = iconView
        textField = nameField

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
            nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameField.trailingAnchor.constraint(equalTo: arrowView.leadingAnchor, constant: -6),

            arrowView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            arrowView.centerYAnchor.constraint(equalTo: centerYAnchor),
            arrowView.widthAnchor.constraint(equalToConstant: 10),
            arrowView.heightAnchor.constraint(equalToConstant: 10),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func configure(entry: FileEntry) {
        iconView.image = IconCache.shared.icon(for: entry, size: 16)
        iconView.alphaValue = entry.isHidden ? 0.55 : 1.0
        nameField.stringValue = entry.name
        nameField.textColor = entry.isHidden ? .secondaryLabelColor : .labelColor
        arrowView.isHidden = !entry.isTraversableDirectory
    }
}
