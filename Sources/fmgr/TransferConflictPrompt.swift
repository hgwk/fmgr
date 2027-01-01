import AppKit
import FmgrCore

/// Asks once per batch what to do with every name conflict.
@MainActor
enum TransferConflictPrompt {
    private static let maxListedNames = 3

    /// Returns nil when the user cancels the whole transfer.
    static func ask(plan: TransferConflictPlan, destination: URL) -> ConflictResolution? {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title(for: plan, folderName: DirectoryHistory.displayTitle(for: destination.path))
        alert.informativeText = details(for: plan)

        alert.addButton(withTitle: "Keep Both")
        alert.addButton(withTitle: "Skip")
        let overwriteButton = alert.addButton(withTitle: plan.canMerge ? "Merge" : "Replace")
        overwriteButton.hasDestructiveAction = true
        overwriteButton.isEnabled = plan.canMerge || canReplace(plan)
        alert.addButton(withTitle: "Cancel")

        switch alert.runModal() {
        case .alertFirstButtonReturn: return .keepBoth
        case .alertSecondButtonReturn: return .skip
        case .alertThirdButtonReturn: return plan.canMerge ? .merge : .replace
        default: return nil
        }
    }

    private static func canReplace(_ plan: TransferConflictPlan) -> Bool {
        plan.existingCount > 0 && !plan.containsDirectoryConflict
    }

    private static func title(for plan: TransferConflictPlan, folderName: String) -> String {
        let count = plan.conflicts.count
        if plan.existingCount == 0 {
            return "\(count) incoming \(count == 1 ? "item has" : "items have") the same name as another incoming item"
        }
        if count == 1, let name = plan.conflicts.first?.source.lastPathComponent {
            return "“\(name)” already exists in “\(folderName)”"
        }
        return "\(count) items already exist in “\(folderName)”"
    }

    private static func details(for plan: TransferConflictPlan) -> String {
        var lines: [String] = []
        if plan.conflicts.count > 1 {
            var names = plan.conflicts.prefix(maxListedNames).map(\.source.lastPathComponent)
            let hiddenCount = plan.conflicts.count - names.count
            if hiddenCount > 0 { names.append("and \(hiddenCount) more") }
            lines.append(names.joined(separator: ", "))
        }
        if plan.canMerge {
            lines.append("Merge combines the folders. Files with the same name are replaced, and the existing ones move to the Trash.")
        } else if plan.containsDirectoryConflict {
            lines.append("Folders cannot be replaced. They can only be merged with another ordinary folder that is not inside them.")
        } else if canReplace(plan) {
            lines.append("Replace moves the existing files to the Trash.")
        }
        return lines.joined(separator: "\n\n")
    }
}
