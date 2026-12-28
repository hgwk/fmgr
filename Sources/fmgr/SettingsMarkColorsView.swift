import AppKit
import FmgrCore

/// Compact Indicator Colors picker rows (`active`, `hold`, `done`) embedded in Settings.
@MainActor
final class SettingsMarkColorsView: NSStackView {
    private static let tags = ["active", "hold", "done"]
    private let session: SessionController
    private var rows: [(tag: String, dot: NSView, popup: NSPopUpButton)] = []

    init(session: SessionController) {
        self.session = session
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 7
        translatesAutoresizingMaskIntoConstraints = false
        for tag in Self.tags {
            let row = makeRow(for: tag)
            addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func refresh() {
        for item in rows {
            let override = session.snapshot.bookmarkMarkColors?[item.tag]
            let resolved = BookmarkMarkColor.resolved(tag: item.tag, itemColor: nil, tagColors: session.snapshot.bookmarkMarkColors)
            item.dot.layer?.backgroundColor = FmgrTheme.cgColor(BookmarkBadgeSupport.color(forResolved: resolved), for: effectiveAppearance)
            if let override, let idx = BookmarkMarkColor.allPresets.firstIndex(of: override) {
                item.popup.selectItem(at: idx + 1)
            } else {
                item.popup.selectItem(at: 0)
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    private func makeRow(for tag: String) -> NSStackView {
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        let label = NSTextField(labelWithString: tag)
        label.font = FmgrTheme.monoDigit(size: 12, weight: .medium)
        label.textColor = .labelColor
        label.setContentHuggingPriority(.required, for: .horizontal)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)

        let popup = NSPopUpButton()
        popup.controlSize = .small
        let defaultName = BookmarkMarkColor.defaultPreset(forTag: tag).capitalized
        popup.addItem(withTitle: "Default (\(defaultName))")
        for preset in BookmarkMarkColor.allPresets {
            popup.addItem(withTitle: preset.capitalized)
        }
        popup.setAccessibilityLabel("Indicator color for \(tag)")
        popup.toolTip = "Choose dot color for --mark \(tag)"
        popup.target = self
        popup.action = #selector(popupChanged(_:))
        popup.tag = Self.tags.firstIndex(of: tag) ?? 0
        popup.setContentHuggingPriority(.required, for: .horizontal)
        popup.widthAnchor.constraint(equalToConstant: 148).isActive = true

        rows.append((tag: tag, dot: dot, popup: popup))
        let stack = NSStackView(views: [dot, label, spacer, popup])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    @objc private func popupChanged(_ sender: NSPopUpButton) {
        guard Self.tags.indices.contains(sender.tag) else { return }
        let tag = Self.tags[sender.tag]
        let selected = sender.indexOfSelectedItem
        let color: String? = selected <= 0 ? nil : BookmarkMarkColor.allPresets[selected - 1]
        session.setBookmarkMarkColor(color, forTag: tag)
        refresh()
    }
}
