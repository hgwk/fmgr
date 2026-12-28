import AppKit

@MainActor
enum FileActionPrompts {
    static func promptForText(
        window: NSWindow?,
        title: String,
        message: String,
        initialValue: String,
        confirmTitle: String,
        selectStemOnly: Bool = false,
        allowEmpty: Bool = false
    ) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.stringValue = initialValue
        field.lineBreakMode = .byTruncatingMiddle
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        if selectStemOnly, let editor = field.currentEditor() {
            selectFilenameStem(initialValue, in: editor)
        } else {
            DispatchQueue.main.async {
                if selectStemOnly, let editor = field.currentEditor() {
                    selectFilenameStem(initialValue, in: editor)
                } else {
                    field.selectText(nil)
                }
            }
        }

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return (value.isEmpty && !allowEmpty) ? nil : value
    }

    static func confirm(
        title: String,
        message: String,
        confirmTitle: String,
        destructive: Bool = false
    ) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = destructive ? .warning : .informational
        let button = alert.addButton(withTitle: confirmTitle)
        if destructive {
            button.hasDestructiveAction = true
        }
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func showError(title: String = "Operation Failed", message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private static func selectFilenameStem(_ value: String, in editor: NSText) {
        let ns = value as NSString
        if value.hasPrefix(".") && !value.dropFirst().contains(".") {
            editor.selectedRange = NSRange(location: 0, length: ns.length)
            return
        }
        let ext = ns.pathExtension
        if ext.isEmpty {
            editor.selectedRange = NSRange(location: 0, length: ns.length)
        } else {
            editor.selectedRange = NSRange(location: 0, length: max(0, ns.length - ext.count - 1))
        }
    }
}
