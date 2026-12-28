import AppKit
import FmgrCore

@MainActor
struct CollectedCommand {
    let paletteItem: CommandPaletteItem
    let action: Selector
    weak var explicitTarget: AnyObject?
    let probeItem: NSMenuItem
}

/// Walks `NSApp.mainMenu` while the document window is key and evaluates live responder-chain enablement.
@MainActor
enum CommandPaletteMenuCollector {
    private static let ignoredSubmenus: Set<String> = ["Apple", "Services"]
    private static let ignoredTitles: Set<String> = [
        "Start Dictation…",
        "Start Dictation",
        "Emoji & Symbols",
        "Dictation",
        "Command Palette…",
        "Services",
    ]

    static func collect(from mainMenu: NSMenu?) -> [CollectedCommand] {
        guard let mainMenu else { return [] }
        var collected: [CollectedCommand] = []
        for item in mainMenu.items {
            guard !item.isSeparatorItem, !item.isHidden else { continue }
            guard let submenu = item.submenu else { continue }
            let section = submenu.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if section.isEmpty || ignoredSubmenus.contains(section) { continue }
            walk(submenu, breadcrumbs: [section], into: &collected)
        }
        return collected
    }

    private static func walk(
        _ menu: NSMenu,
        breadcrumbs: [String],
        into results: inout [CollectedCommand]
    ) {
        for (index, item) in menu.items.enumerated() {
            guard !item.isSeparatorItem, !item.isHidden else { continue }
            let rawTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTitle.isEmpty, !ignoredTitles.contains(rawTitle) else { continue }

            if let submenu = item.submenu {
                if ignoredSubmenus.contains(submenu.title) || ignoredSubmenus.contains(rawTitle) { continue }
                walk(submenu, breadcrumbs: breadcrumbs + [rawTitle], into: &results)
                continue
            }

            guard let action = item.action else { continue }
            if action == #selector(MainWindowController.showCommandPalette(_:)) { continue }

            let probe = (item.copy() as? NSMenuItem) ?? NSMenuItem(title: rawTitle, action: action, keyEquivalent: item.keyEquivalent)
            probe.target = item.target
            probe.tag = item.tag
            probe.representedObject = item.representedObject
            let isEnabled = evaluateEnablement(for: probe, action: action, explicitTarget: item.target)
            let displayTitle = probe.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalTitle = displayTitle.isEmpty ? rawTitle : displayTitle
            let sectionPath = breadcrumbs.joined(separator: " → ")
            let shortcut = formatShortcut(keyEquivalent: item.keyEquivalent, modifiers: item.keyEquivalentModifierMask)
            let id = "\(sectionPath)|\(index)|\(NSStringFromSelector(action))|\(item.tag)|\(finalTitle)"

            results.append(CollectedCommand(
                paletteItem: CommandPaletteItem(
                    id: id,
                    title: finalTitle,
                    sectionPath: sectionPath,
                    shortcutDisplay: shortcut,
                    isEnabled: isEnabled
                ),
                action: action,
                explicitTarget: item.target,
                probeItem: probe
            ))
        }
    }

    private static func evaluateEnablement(
        for probe: NSMenuItem,
        action: Selector,
        explicitTarget: AnyObject?
    ) -> Bool {
        guard let target = NSApp.target(forAction: action, to: explicitTarget, from: probe) as AnyObject? else {
            return false
        }
        if let menuValidator = target as? any NSMenuItemValidation {
            return menuValidator.validateMenuItem(probe)
        }
        if let uiValidator = target as? any NSUserInterfaceValidations {
            return uiValidator.validateUserInterfaceItem(probe)
        }
        return probe.isEnabled
    }

    static func formatShortcut(keyEquivalent: String, modifiers: NSEvent.ModifierFlags) -> String {
        guard !keyEquivalent.isEmpty else { return "" }
        var prefix = ""
        if modifiers.contains(.control) { prefix += "⌃" }
        if modifiers.contains(.option) { prefix += "⌥" }
        if modifiers.contains(.shift) { prefix += "⇧" }
        if modifiers.contains(.command) { prefix += "⌘" }

        let keyText: String
        switch keyEquivalent {
        case "\r", "\n": keyText = "↩"
        case "\u{08}", "\u{7f}": keyText = "⌫"
        case "\u{1b}": keyText = "⎋"
        case "\t": keyText = "⇥"
        case " ": keyText = "Space"
        case String(UnicodeScalar(NSF2FunctionKey)!): keyText = "F2"
        case String(UnicodeScalar(NSF5FunctionKey)!): keyText = "F5"
        case String(UnicodeScalar(NSF6FunctionKey)!): keyText = "F6"
        case String(UnicodeScalar(NSUpArrowFunctionKey)!): keyText = "↑"
        case String(UnicodeScalar(NSDownArrowFunctionKey)!): keyText = "↓"
        case String(UnicodeScalar(NSLeftArrowFunctionKey)!): keyText = "←"
        case String(UnicodeScalar(NSRightArrowFunctionKey)!): keyText = "→"
        default: keyText = keyEquivalent.uppercased()
        }
        return prefix + keyText
    }
}

@MainActor
final class CommandPaletteRowContainerView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let pillRect = bounds.insetBy(dx: 8, dy: 2)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: 7, yRadius: 7)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            FmgrTheme.cobaltSoft.setFill()
            path.fill()
            FmgrTheme.cobalt.withAlphaComponent(0.32).setStroke()
            path.lineWidth = 0.5
            path.stroke()
        }
    }

    override func drawBackground(in dirtyRect: NSRect) {}

    override var isEmphasized: Bool {
        get { false }
        set {}
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

@MainActor
final class CommandPaletteRowView: NSTableCellView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let sectionLabel = NSTextField(labelWithString: "")
    private let shortcutBadge = NSTextField(labelWithString: "")
    private let shortcutWell = NSView()

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        sectionLabel.font = .systemFont(ofSize: 11)
        sectionLabel.textColor = FmgrTheme.secondaryInk
        sectionLabel.lineBreakMode = .byTruncatingHead
        sectionLabel.setContentHuggingPriority(.required, for: .horizontal)
        sectionLabel.translatesAutoresizingMaskIntoConstraints = false

        shortcutWell.wantsLayer = true
        shortcutWell.translatesAutoresizingMaskIntoConstraints = false
        shortcutBadge.font = FmgrTheme.monoDigit(size: 10.5, weight: .medium)
        shortcutBadge.textColor = FmgrTheme.secondaryInk
        shortcutBadge.alignment = .center
        shortcutBadge.translatesAutoresizingMaskIntoConstraints = false
        shortcutWell.addSubview(shortcutBadge)

        addSubview(titleLabel); addSubview(sectionLabel); addSubview(shortcutWell)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            sectionLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 8),
            sectionLabel.trailingAnchor.constraint(equalTo: shortcutWell.leadingAnchor, constant: -10),
            sectionLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcutWell.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            shortcutWell.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcutWell.heightAnchor.constraint(equalToConstant: 20),
            shortcutBadge.leadingAnchor.constraint(equalTo: shortcutWell.leadingAnchor, constant: 6),
            shortcutBadge.trailingAnchor.constraint(equalTo: shortcutWell.trailingAnchor, constant: -6),
            shortcutBadge.centerYAnchor.constraint(equalTo: shortcutWell.centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func configure(item: CommandPaletteItem) {
        titleLabel.stringValue = item.title
        titleLabel.textColor = item.isEnabled ? .labelColor : .tertiaryLabelColor
        sectionLabel.stringValue = item.sectionPath
        sectionLabel.alphaValue = item.isEnabled ? 1.0 : 0.6
        if item.shortcutDisplay.isEmpty {
            shortcutWell.isHidden = true
            shortcutBadge.stringValue = ""
        } else {
            shortcutWell.isHidden = false
            shortcutBadge.stringValue = item.shortcutDisplay
            shortcutBadge.alphaValue = item.isEnabled ? 1.0 : 0.5
            FmgrTheme.applyRecessedWell(shortcutWell.layer, cornerRadius: 5, borderWidth: 0.5, appearance: effectiveAppearance)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if !shortcutWell.isHidden {
            FmgrTheme.applyRecessedWell(shortcutWell.layer, cornerRadius: 5, borderWidth: 0.5, appearance: effectiveAppearance)
        }
    }
}
