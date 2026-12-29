import AppKit
import FmgrCore

/// Recessed Chrome-style omnibox combining clickable breadcrumbs, inline ⌘L path editing,
/// and the right-edge ⌘D bookmark star toggle.
@MainActor
final class OmniboxView: NSView, NSTextFieldDelegate {
    private let breadcrumb = BreadcrumbBar()
    private let editField = NSTextField()
    private let starButton = NSButton()
    private var currentPath = NSHomeDirectory()
    private var isEditing = false

    override var mouseDownCanMoveWindow: Bool { false }

    var onNavigate: ((String) -> Void)?
    var onSubmitNonPath: ((String) -> Void)?
    var onToggleBookmark: (() -> Void)?
    var onCancelEdit: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func update(path: String, isBookmarked: Bool) {
        currentPath = DirectoryHistory.normalize(path)
        breadcrumb.setPath(currentPath)
        let symbol = isBookmarked ? "star.fill" : "star"
        starButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Toggle Bookmark")
        starButton.contentTintColor = isBookmarked ? FmgrTheme.cobalt : FmgrTheme.secondaryInk
        starButton.toolTip = isBookmarked ? "Remove Bookmark (⌘D)" : "Bookmark Folder (⌘D)"
    }

    func beginEditing() {
        guard !isEditing else {
            window?.makeFirstResponder(editField)
            editField.selectText(nil)
            return
        }
        isEditing = true
        breadcrumb.isHidden = true
        editField.isHidden = false
        editField.stringValue = currentPath
        needsDisplay = true
        window?.makeFirstResponder(editField)
        editField.selectText(nil)
    }

    func endEditing(restoreFocus: Bool = false) {
        guard isEditing else { return }
        isEditing = false
        editField.isHidden = true
        breadcrumb.isHidden = false
        needsDisplay = true
        if restoreFocus {
            onCancelEdit?()
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        endEditing(restoreFocus: false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            endEditing(restoreFocus: true)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            let raw = editField.stringValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            endEditing(restoreFocus: false)
            guard !raw.isEmpty else {
                onCancelEdit?()
                return true
            }
            if let resolved = resolveDirectoryPath(raw) {
                onNavigate?(resolved)
                onCancelEdit?()
                return true
            }
            onSubmitNonPath?(raw)
            return true
        default:
            return false
        }
    }

    private func resolveDirectoryPath(_ raw: String) -> String? {
        let engine = LocalFileSystemEngine()
        let candidates: [String]
        if raw.hasPrefix("/") || raw.hasPrefix("~") {
            candidates = [DirectoryHistory.normalize(raw)]
        } else {
            let joined = (currentPath as NSString).appendingPathComponent(raw)
            candidates = [DirectoryHistory.normalize(joined)]
        }
        for candidate in candidates {
            if engine.directoryExists(at: URL(fileURLWithPath: candidate)) {
                return candidate
            }
            let nfc = candidate.precomposedStringWithCanonicalMapping
            if engine.directoryExists(at: URL(fileURLWithPath: nfc)) { return nfc }
            let nfd = candidate.decomposedStringWithCanonicalMapping
            if engine.directoryExists(at: URL(fileURLWithPath: nfd)) { return nfd }
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        beginEditing()
    }

    private func setup() {
        wantsLayer = true
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 28).isActive = true

        breadcrumb.showsWellChrome = false
        breadcrumb.translatesAutoresizingMaskIntoConstraints = false
        breadcrumb.onNavigate = { [weak self] path in self?.onNavigate?(path) }
        breadcrumb.onClickEmptySpace = { [weak self] in self?.beginEditing() }
        breadcrumb.setContentHuggingPriority(.defaultLow, for: .horizontal)
        breadcrumb.setContentCompressionResistancePriority(.fittingSizeCompression, for: .horizontal)

        editField.isHidden = true
        editField.isBordered = false
        editField.drawsBackground = false
        editField.focusRingType = .none
        editField.font = FmgrTheme.monoDigit(size: 12)
        editField.textColor = .labelColor
        editField.placeholderString = "Enter path or search…"
        editField.delegate = self
        editField.translatesAutoresizingMaskIntoConstraints = false

        starButton.image = NSImage(systemSymbolName: "star", accessibilityDescription: "Toggle Bookmark")
        starButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
        starButton.isBordered = false
        starButton.contentTintColor = FmgrTheme.secondaryInk
        starButton.target = self
        starButton.action = #selector(starClicked)
        starButton.toolTip = "Bookmark Folder (⌘D)"
        starButton.setContentHuggingPriority(.required, for: .horizontal)
        starButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        starButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(breadcrumb)
        addSubview(editField)
        addSubview(starButton)

        NSLayoutConstraint.activate([
            breadcrumb.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            breadcrumb.trailingAnchor.constraint(equalTo: starButton.leadingAnchor, constant: -2),
            breadcrumb.topAnchor.constraint(equalTo: topAnchor),
            breadcrumb.bottomAnchor.constraint(equalTo: bottomAnchor),

            editField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            editField.trailingAnchor.constraint(equalTo: starButton.leadingAnchor, constant: -4),
            editField.centerYAnchor.constraint(equalTo: centerYAnchor),

            starButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            starButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            starButton.widthAnchor.constraint(equalToConstant: 24),
            starButton.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let appearance = effectiveAppearance
        FmgrTheme.applyRecessedWell(layer, cornerRadius: 7, borderWidth: 0.5, appearance: appearance)
        if isEditing {
            layer?.borderWidth = 1.0
            layer?.borderColor = FmgrTheme.cgColor(FmgrTheme.cobalt.withAlphaComponent(0.85), for: appearance)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    @objc private func starClicked() {
        onToggleBookmark?()
    }
}
