import Foundation

public struct BatchRenameRule: Equatable, Sendable {
    public var find: String
    public var replace: String
    public var useRegex: Bool
    public var prefix: String
    public var suffix: String
    public var sequenceEnabled: Bool
    public var sequenceStart: Int
    public var sequencePadding: Int
    public var sequencePrefix: String
    public var bumpVersion: Bool
    public var prependDate: Bool

    public init(
        find: String = "",
        replace: String = "",
        useRegex: Bool = false,
        prefix: String = "",
        suffix: String = "",
        sequenceEnabled: Bool = false,
        sequenceStart: Int = 1,
        sequencePadding: Int = 2,
        sequencePrefix: String = "_",
        bumpVersion: Bool = false,
        prependDate: Bool = false
    ) {
        self.find = find
        self.replace = replace
        self.useRegex = useRegex
        self.prefix = prefix
        self.suffix = suffix
        self.sequenceEnabled = sequenceEnabled
        self.sequenceStart = sequenceStart
        self.sequencePadding = max(1, sequencePadding)
        self.sequencePrefix = sequencePrefix
        self.bumpVersion = bumpVersion
        self.prependDate = prependDate
    }
}

public struct BatchRenamePreviewRow: Equatable, Sendable {
    public let sourceURL: URL
    public let originalName: String
    public let proposedName: String
    public let destinationURL: URL
    public let error: String?
    public let isChanged: Bool

    public init(
        sourceURL: URL,
        originalName: String,
        proposedName: String,
        destinationURL: URL,
        error: String?,
        isChanged: Bool
    ) {
        self.sourceURL = sourceURL
        self.originalName = originalName
        self.proposedName = proposedName
        self.destinationURL = destinationURL
        self.error = error
        self.isChanged = isChanged
    }
}

/// One proposed name before collision checks.
struct BatchRenameProposal {
    let entry: FileEntry
    let name: String
    let validationError: String?
}

public enum BatchRenameError: Error, LocalizedError, Equatable, Sendable {
    case hasConflicts(String)

    public var errorDescription: String? {
        switch self {
        case let .hasConflicts(detail): return "Cannot batch rename: \(detail)"
        }
    }
}

public enum BatchRenamePlanner {
    private static let versionRegex = try! NSRegularExpression(pattern: "(?:^|[_\\-\\s])[vV](\\d+)$")

    public static func plan(
        entries: [FileEntry],
        rule: BatchRenameRule,
        existingNamesInParent: [URL: Set<String>],
        date: Date = Date()
    ) -> (rows: [BatchRenamePreviewRow], regexError: String?) {
        let compiledRegex: NSRegularExpression?
        if rule.useRegex && !rule.find.isEmpty {
            do {
                compiledRegex = try NSRegularExpression(pattern: rule.find)
            } catch {
                let untouched = entries.map {
                    BatchRenamePreviewRow(
                        sourceURL: $0.url,
                        originalName: $0.name,
                        proposedName: $0.name,
                        destinationURL: $0.url,
                        error: nil,
                        isChanged: false
                    )
                }
                return (untouched, error.localizedDescription)
            }
        } else {
            compiledRegex = nil
        }

        let dateToken = rule.prependDate ? formattedDateToken(for: date) : ""
        var proposals: [BatchRenameProposal] = []
        proposals.reserveCapacity(entries.count)

        for (index, entry) in entries.enumerated() {
            let (stemRaw, ext) = splitName(entry.name, isTraversableDirectory: entry.isTraversableDirectory)
            var stem = stemRaw

            if !rule.find.isEmpty {
                if let compiledRegex {
                    let nsRange = NSRange(stem.startIndex..<stem.endIndex, in: stem)
                    stem = compiledRegex.stringByReplacingMatches(in: stem, range: nsRange, withTemplate: rule.replace)
                } else {
                    stem = stem.replacingOccurrences(of: rule.find, with: rule.replace)
                }
            }
            if rule.bumpVersion {
                stem = bumpVersionInStem(stem)
            }
            stem = rule.prefix + dateToken + stem
            stem += rule.suffix
            if rule.sequenceEnabled {
                let seqNum = rule.sequenceStart + index
                let seqText = String(format: "%0*d", max(1, rule.sequencePadding), seqNum)
                stem += rule.sequencePrefix + seqText
            }

            let proposed = ext.isEmpty ? stem : "\(stem).\(ext)"
            var validationError: String?
            if proposed != entry.name {
                do { _ = try FileOperations.validateFileName(proposed) }
                catch { validationError = error.localizedDescription }
            }
            proposals.append(BatchRenameProposal(entry: entry, name: proposed, validationError: validationError))
        }
        return (previewRows(for: proposals, existingNamesInParent: existingNamesInParent), nil)
    }

    /// Shared collision check for every way of proposing names (rules or an edited name list).
    static func previewRows(
        for proposals: [BatchRenameProposal],
        existingNamesInParent: [URL: Set<String>]
    ) -> [BatchRenamePreviewRow] {
        let normalizedExisting: [String: Set<String>] = Dictionary(
            uniqueKeysWithValues: existingNamesInParent.map { url, names in
                (DirectoryHistory.normalize(url.path), Set(names.map(collisionKey)))
            }
        )
        let draftRows = proposals.map { item in
            let parentURL = item.entry.url.deletingLastPathComponent()
            return (
                entry: item.entry,
                parentKey: DirectoryHistory.normalize(parentURL.path),
                proposed: item.name,
                destURL: parentURL.appendingPathComponent(item.name),
                validationError: item.validationError
            )
        }

        var movingSourcesByParent: [String: Set<String>] = [:]
        var proposedCountsByParent: [String: [String: Int]] = [:]
        var unchangedKeysByParent: [String: Set<String>] = [:]
        for item in draftRows {
            let pKey = collisionKey(item.proposed)
            proposedCountsByParent[item.parentKey, default: [:]][pKey, default: 0] += 1
            if item.proposed != item.entry.name {
                movingSourcesByParent[item.parentKey, default: []].insert(collisionKey(item.entry.name))
            } else {
                unchangedKeysByParent[item.parentKey, default: []].insert(collisionKey(item.entry.name))
            }
        }

        return draftRows.map { item -> BatchRenamePreviewRow in
            let changed = item.proposed != item.entry.name
            var error = item.validationError
            if changed && error == nil {
                let pKey = collisionKey(item.proposed)
                let dupCount = proposedCountsByParent[item.parentKey]?[pKey] ?? 0
                if dupCount > 1 {
                    error = "Duplicate target name"
                } else {
                    let existing = normalizedExisting[item.parentKey] ?? []
                    let moving = movingSourcesByParent[item.parentKey] ?? []
                    let unchanged = unchangedKeysByParent[item.parentKey] ?? []
                    if unchanged.contains(pKey) || (existing.contains(pKey) && !moving.contains(pKey)) {
                        error = "Name already exists"
                    }
                }
            }
            return BatchRenamePreviewRow(
                sourceURL: item.entry.url,
                originalName: item.entry.name,
                proposedName: item.proposed,
                destinationURL: item.destURL,
                error: error,
                isChanged: changed
            )
        }
    }

    /// Two-phase rename via hidden temp names in each item's own parent folder so swaps and chained bumps succeed safely.
    public static func apply(rows: [BatchRenamePreviewRow], using fileManager: FileManager = .default) throws -> [FileMoveRecord] {
        let changed = rows.filter(\.isChanged)
        if let conflict = changed.first(where: { $0.error != nil }) {
            throw BatchRenameError.hasConflicts(conflict.error ?? conflict.proposedName)
        }
        guard !changed.isEmpty else { return [] }

        var staged: [(source: URL, temp: URL, dest: URL)] = []
        staged.reserveCapacity(changed.count)
        do {
            for row in changed {
                let parent = row.sourceURL.deletingLastPathComponent()
                let temp = parent.appendingPathComponent(".fmgr-rename-\(UUID().uuidString)")
                try fileManager.moveItem(at: row.sourceURL, to: temp)
                staged.append((row.sourceURL, temp, row.destinationURL))
            }
        } catch {
            for done in staged.reversed() { try? fileManager.moveItem(at: done.temp, to: done.source) }
            throw error
        }

        var finishedCount = 0
        do {
            for item in staged {
                try fileManager.moveItem(at: item.temp, to: item.dest)
                finishedCount += 1
            }
        } catch {
            for idx in stride(from: finishedCount - 1, through: 0, by: -1) {
                try? fileManager.moveItem(at: staged[idx].dest, to: staged[idx].temp)
            }
            for item in staged.reversed() { try? fileManager.moveItem(at: item.temp, to: item.source) }
            throw error
        }
        return staged.map { FileMoveRecord(from: $0.source, to: $0.dest) }
    }

    private static func splitName(_ name: String, isTraversableDirectory: Bool) -> (stem: String, ext: String) {
        if isTraversableDirectory { return (name, "") }
        if name.hasPrefix(".") && !name.dropFirst().contains(".") { return (name, "") }
        let ns = name as NSString
        let ext = ns.pathExtension
        return ext.isEmpty ? (name, "") : (ns.deletingPathExtension, ext)
    }

    private static func bumpVersionInStem(_ stem: String) -> String {
        let range = NSRange(stem.startIndex..<stem.endIndex, in: stem)
        guard let match = versionRegex.firstMatch(in: stem, range: range),
              let digitRange = Range(match.range(at: 1), in: stem),
              let number = Int(stem[digitRange]) else {
            return stem
        }
        let width = stem[digitRange].count
        let bumped = String(format: "%0*d", max(1, width), number + 1)
        var updated = stem
        updated.replaceSubrange(digitRange, with: bumped)
        return updated
    }

    private static func formattedDateToken(for date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMMdd_"
        return fmt.string(from: date)
    }

    private static func collisionKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }
}
