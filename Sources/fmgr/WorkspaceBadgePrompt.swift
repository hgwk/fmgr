import AppKit

@MainActor
enum WorkspaceBadgePrompt {
    static let presets = ["💼", "🏠", "🚀", "🎨", "📁", "⚡", "🧪", "📚"]

    static func promptForNewWorkspace(initialName: String) -> (name: String, badge: String?)? {
        let alert = NSAlert()
        alert.messageText = "New Workspace"
        alert.informativeText = "Name this workspace and optionally choose an icon or emoji."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")

        let nameField = NSTextField(frame: .zero)
        nameField.stringValue = initialName
        nameField.placeholderString = "Workspace name"
        nameField.lineBreakMode = .byTruncatingMiddle

        let picker = BadgePickerView(initialBadge: nil)
        let container = NSStackView(views: [nameField, picker])
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 10
        container.frame = NSRect(x: 0, y: 0, width: 320, height: 92)
        nameField.widthAnchor.constraint(equalToConstant: 320).isActive = true
        picker.widthAnchor.constraint(equalToConstant: 320).isActive = true

        alert.accessoryView = container
        alert.window.initialFirstResponder = nameField
        DispatchQueue.main.async { nameField.selectText(nil) }

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return (name, picker.trimmedBadge)
    }

    static func promptForBadge(workspaceName: String, initialBadge: String?) -> String?? {
        let alert = NSAlert()
        alert.messageText = "Workspace Icon"
        alert.informativeText = "Type or paste any emoji/symbol for \"\(workspaceName)\", or pick a preset."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let picker = BadgePickerView(initialBadge: initialBadge)
        picker.frame = NSRect(x: 0, y: 0, width: 320, height: 60)
        alert.accessoryView = picker
        alert.window.initialFirstResponder = picker.field
        DispatchQueue.main.async { picker.field.selectText(nil) }

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return .some(picker.trimmedBadge)
    }
}

@MainActor
private final class BadgePickerView: NSStackView {
    let field = NSTextField()

    var trimmedBadge: String? {
        let raw = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : raw
    }

    init(initialBadge: String?) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 8

        field.stringValue = initialBadge ?? ""
        field.placeholderString = "Emoji or short icon (optional)"
        field.font = .systemFont(ofSize: 13)

        let clearButton = NSButton(title: "Clear", target: self, action: #selector(clearClicked))
        clearButton.bezelStyle = .rounded
        clearButton.controlSize = .small

        let inputRow = NSStackView(views: [field, clearButton])
        inputRow.orientation = .horizontal
        inputRow.spacing = 8
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true

        let presetsRow = NSStackView()
        presetsRow.orientation = .horizontal
        presetsRow.spacing = 4
        for emoji in WorkspaceBadgePrompt.presets {
            let button = NSButton(title: emoji, target: self, action: #selector(presetClicked(_:)))
            button.bezelStyle = .rounded
            button.font = .systemFont(ofSize: 14)
            button.widthAnchor.constraint(equalToConstant: 36).isActive = true
            button.heightAnchor.constraint(equalToConstant: 28).isActive = true
            presetsRow.addArrangedSubview(button)
        }

        addArrangedSubview(inputRow)
        addArrangedSubview(presetsRow)
        inputRow.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    @objc private func presetClicked(_ sender: NSButton) {
        field.stringValue = sender.title
    }

    @objc private func clearClicked() {
        field.stringValue = ""
    }
}
