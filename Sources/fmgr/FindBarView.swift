import AppKit

@MainActor
final class FindBarView: NSView, NSTextFieldDelegate {
    static let expandedHeight: CGFloat = 30

    private let wellView = NSView()
    private let iconView = NSImageView()
    private let searchField = NSTextField()
    private let countLabel = NSTextField(labelWithString: "")
    private let closeButton = NSButton()
    private let bottomHairline = FmgrTheme.hairlineView(horizontal: true)

    private let countFormatter: NumberFormatter = {
        let fmt = NumberFormatter()
        fmt.numberStyle = .decimal
        return fmt
    }()

    var query: String { searchField.stringValue }
    var onQueryChange: ((String) -> Void)?
    var onMoveSelection: ((Int) -> Void)?
    var onOpenSelected: (() -> Void)?
    var onDismiss: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func focusField() {
        window?.makeFirstResponder(searchField)
        searchField.selectText(nil)
    }

    func clear() {
        searchField.stringValue = ""
        countLabel.stringValue = ""
    }

    func updateCount(matched: Int, total: Int, hasQuery: Bool) {
        guard total > 0 || hasQuery else {
            countLabel.stringValue = ""
            return
        }
        let m = countFormatter.string(from: NSNumber(value: matched)) ?? "\(matched)"
        let t = countFormatter.string(from: NSNumber(value: total)) ?? "\(total)"
        countLabel.stringValue = hasQuery ? "\(m) / \(t)" : "\(t)"
        countLabel.textColor = (hasQuery && matched == 0) ? .systemOrange : FmgrTheme.accentText
    }

    func controlTextDidChange(_ obj: Notification) {
        onQueryChange?(searchField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            onDismiss?()
            return true
        case #selector(NSResponder.moveDown(_:)):
            onMoveSelection?(1)
            return true
        case #selector(NSResponder.moveUp(_:)):
            onMoveSelection?(-1)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            onOpenSelected?()
            return true
        default:
            return false
        }
    }

    private func setup() {
        wantsLayer = true
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = false

        iconView.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Filter")
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        iconView.contentTintColor = .secondaryLabelColor
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        searchField.placeholderString = "Filter this folder…"
        searchField.font = .systemFont(ofSize: 12)
        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.delegate = self
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        searchField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        searchField.translatesAutoresizingMaskIntoConstraints = false

        wellView.wantsLayer = true
        wellView.translatesAutoresizingMaskIntoConstraints = false

        countLabel.font = FmgrTheme.monoDigit(size: 11, weight: .medium)
        countLabel.textColor = FmgrTheme.accentText
        countLabel.alignment = .right
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close Find")
        closeButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
        closeButton.isBordered = false
        closeButton.contentTintColor = .tertiaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.toolTip = "Close Find (Esc)"
        closeButton.setContentHuggingPriority(.required, for: .horizontal)
        closeButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        wellView.addSubview(iconView)
        wellView.addSubview(searchField)
        wellView.addSubview(countLabel)
        addSubview(wellView)
        addSubview(closeButton)
        addSubview(bottomHairline)

        NSLayoutConstraint.activate([
            wellView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            wellView.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -6),
            wellView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            wellView.bottomAnchor.constraint(equalTo: bottomHairline.topAnchor, constant: -4),

            iconView.leadingAnchor.constraint(equalTo: wellView.leadingAnchor, constant: 7),
            iconView.centerYAnchor.constraint(equalTo: wellView.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 13),

            searchField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 5),
            searchField.centerYAnchor.constraint(equalTo: wellView.centerYAnchor),
            searchField.trailingAnchor.constraint(equalTo: countLabel.leadingAnchor, constant: -6),

            countLabel.trailingAnchor.constraint(equalTo: wellView.trailingAnchor, constant: -8),
            countLabel.centerYAnchor.constraint(equalTo: wellView.centerYAnchor),

            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            closeButton.centerYAnchor.constraint(equalTo: wellView.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 18),
            closeButton.heightAnchor.constraint(equalToConstant: 18),

            bottomHairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomHairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomHairline.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let appearance = effectiveAppearance
        layer?.backgroundColor = NSColor.clear.cgColor
        FmgrTheme.applyRecessedWell(wellView.layer, cornerRadius: 6, borderWidth: 0.5, appearance: appearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    @objc private func closeClicked() {
        onDismiss?()
    }
}
