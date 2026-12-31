import Foundation

/// Turns an edited, newline-separated list of filenames into batch rename preview rows.
/// Line N names entry N; collisions and the rename itself reuse `BatchRenamePlanner`.
public enum BatchRenameNameList {
    public struct Result: Equatable, Sendable {
        public let rows: [BatchRenamePreviewRow]
        /// The first problem that blocks renaming, or nil when the list is valid.
        public let message: String?

        /// Actual renames only; empty while the list has a problem.
        public var plan: [BatchRenamePreviewRow] {
            message == nil ? rows.filter(\.isChanged) : []
        }
    }

    public static func text(for names: [String]) -> String {
        names.joined(separator: "\n")
    }

    /// The first name that cannot be shown on a single line, if any.
    public static func unlistableName(in entries: [FileEntry]) -> String? {
        entries.first { $0.name.unicodeScalars.contains { $0 == "\n" || $0 == "\r" } }?.name
    }

    /// Text to show when the name list opens: a draft the user changed is kept,
    /// while an untouched or blank one is replaced by `names`.
    public static func textOnOpen(draft: String, seed: String?, names: [String]) -> String {
        let isBlank = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // Compare scalars: a composed/decomposed difference is still an edit to keep.
        let isEdited = seed.map { !$0.unicodeScalars.elementsEqual(draft.unicodeScalars) } ?? false
        return isEdited && !isBlank ? draft : text(for: names)
    }

    public static func parse(
        text: String,
        entries: [FileEntry],
        existingNamesInParent: [URL: Set<String>] = [:]
    ) -> Result {
        if unlistableName(in: entries) != nil {
            return Result(rows: untouched(entries), message: "A selected name contains a line break — use Rules")
        }
        let names = lines(in: text)
        guard names.count == entries.count else {
            let expected = "\(entries.count) line\(entries.count == 1 ? "" : "s")"
            return Result(rows: untouched(entries), message: "Expected \(expected), got \(names.count)")
        }

        let proposals = zip(entries, names).map { entry, name in
            BatchRenameProposal(entry: entry, name: name, validationError: name == entry.name ? nil : problem(with: name))
        }
        let rows = BatchRenamePlanner.previewRows(for: proposals, existingNamesInParent: existingNamesInParent)
        return Result(rows: rows, message: firstProblem(in: rows))
    }

    /// Splits on LF, drops one CR per line (CRLF paste), and ignores a single newline at the end.
    /// Works on scalars because Swift treats CRLF as one `Character`.
    static func lines(in text: String) -> [String] {
        var parts = text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false)
        if parts.count > 1, parts.last?.isEmpty == true { parts.removeLast() }
        return parts.map { part in
            String(part.last == "\r" ? part.dropLast() : part)
        }
    }

    private static func problem(with name: String) -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Name is empty" }
        if name.unicodeScalars.contains("/") { return "Name contains “/”" }
        if name.unicodeScalars.contains(":") { return "Name contains “:”" }
        if name.unicodeScalars.contains("\0") { return "Name contains a NUL character" }
        do { _ = try FileOperations.validateFileName(name) }
        catch { return "“\(name)” is reserved" }
        return nil
    }

    private static func firstProblem(in rows: [BatchRenamePreviewRow]) -> String? {
        guard let index = rows.firstIndex(where: { $0.error != nil }), let error = rows[index].error else { return nil }
        let others = rows.filter { $0.error != nil }.count - 1
        return "Line \(index + 1): \(error)" + (others > 0 ? " (+\(others) more)" : "")
    }

    private static func untouched(_ entries: [FileEntry]) -> [BatchRenamePreviewRow] {
        BatchRenamePlanner.previewRows(
            for: entries.map { BatchRenameProposal(entry: $0, name: $0.name, validationError: nil) },
            existingNamesInParent: [:]
        )
    }
}
