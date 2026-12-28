import Foundation

public struct BookmarkGroup: Equatable, Sendable {
    public let title: String?
    public let paths: [String]

    public init(title: String?, paths: [String]) {
        self.title = title
        self.paths = paths
    }
}

extension WorkspaceState {
    /// Returns ungrouped bookmarks first, followed by named sections in user-defined order
    /// (including empty sections so users can drag folders straight into them).
    public func groupedBookmarks() -> [BookmarkGroup] {
        let order = bookmarkSectionOrder ?? []
        let map = bookmarkSectionByPath ?? [:]
        let validTitles = Set(order)

        var ungrouped: [String] = []
        var bySection: [String: [String]] = [:]
        for title in order { bySection[title] = [] }

        for path in pinnedFolders {
            let normalized = DirectoryHistory.normalize(path)
            if let assigned = map[normalized], validTitles.contains(assigned) {
                bySection[assigned, default: []].append(normalized)
            } else {
                ungrouped.append(normalized)
            }
        }

        var groups: [BookmarkGroup] = []
        if !ungrouped.isEmpty || order.isEmpty {
            groups.append(BookmarkGroup(title: nil, paths: ungrouped))
        }
        for title in order {
            groups.append(BookmarkGroup(title: title, paths: bySection[title] ?? []))
        }
        return groups
    }

    /// Returns bookmarks assigned to the named section (case-insensitive), preserving `pinnedFolders` order.
    public func bookmarks(inSection name: String) -> [String] {
        guard let resolved = matchingSectionTitle(for: name) else { return [] }
        let map = bookmarkSectionByPath ?? [:]
        return pinnedFolders
            .map(DirectoryHistory.normalize)
            .filter { map[$0] == resolved }
    }

    /// Adds (or moves) `path` into `name`, creating the section if absent.
    /// Returns `false` if the section name is blank or `path` is already assigned to that section.
    @discardableResult
    public mutating func addBookmark(_ path: String, toSection name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let normalized = DirectoryHistory.normalize(path)
        let resolvedTitle: String
        if let existing = matchingSectionTitle(for: trimmed) {
            resolvedTitle = existing
        } else {
            var order = bookmarkSectionOrder ?? []
            order.append(trimmed)
            bookmarkSectionOrder = order
            resolvedTitle = trimmed
        }
        let wasPresent = pinnedFolders.contains(normalized)
        let wasHere = bookmarkSectionByPath?[normalized] == resolvedTitle
        if wasPresent && wasHere { return false }
        if !wasPresent { pinnedFolders.append(normalized) }
        var map = bookmarkSectionByPath ?? [:]
        map[normalized] = resolvedTitle
        bookmarkSectionByPath = map
        return true
    }

    /// Removes `path` only when it belongs to `name` (case-insensitive). Leaves ungrouped or other-section bookmarks intact.
    @discardableResult
    public mutating func removeBookmark(_ path: String, fromSection name: String) -> Bool {
        guard let resolved = matchingSectionTitle(for: name) else { return false }
        let normalized = DirectoryHistory.normalize(path)
        guard bookmarkSectionByPath?[normalized] == resolved else { return false }
        pinnedFolders.removeAll { DirectoryHistory.normalize($0) == normalized }
        bookmarkSectionByPath?.removeValue(forKey: normalized)
        if bookmarkSectionByPath?.isEmpty == true { bookmarkSectionByPath = nil }
        bookmarkMarks?.removeValue(forKey: normalized)
        if bookmarkMarks?.isEmpty == true { bookmarkMarks = nil }
        clearBookmarkLabel(for: normalized)
        return true
    }

    private func matchingSectionTitle(for name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        return (bookmarkSectionOrder ?? []).first { $0.lowercased() == lower }
    }

    mutating func rebuildBookmarks(from groups: [BookmarkGroup]) {
        var flat: [String] = []
        var order: [String] = []
        var map: [String: String] = [:]
        for group in groups {
            if let title = group.title {
                order.append(title)
            }
            for path in group.paths {
                let normalized = DirectoryHistory.normalize(path)
                flat.append(normalized)
                if let title = group.title {
                    map[normalized] = title
                }
            }
        }
        pinnedFolders = flat
        bookmarkSectionOrder = order.isEmpty ? nil : order
        bookmarkSectionByPath = map.isEmpty ? nil : map
    }
}

extension SessionController {
    @discardableResult
    public func createBookmarkSection(title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let existing = activeWorkspace.bookmarkSectionOrder ?? []
        if let match = existing.first(where: { $0.lowercased() == trimmed.lowercased() }) {
            return match
        }
        mutateWorkspace { ws in
            var order = ws.bookmarkSectionOrder ?? []
            order.append(trimmed)
            ws.bookmarkSectionOrder = order
        }
        return trimmed
    }

    public func renameBookmarkSection(from oldTitle: String, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let order = activeWorkspace.bookmarkSectionOrder,
              let idx = order.firstIndex(of: oldTitle) else { return }
        if oldTitle.lowercased() != trimmed.lowercased(),
           order.contains(where: { $0.lowercased() == trimmed.lowercased() }) {
            return
        }
        mutateWorkspace { ws in
            var nextOrder = ws.bookmarkSectionOrder ?? []
            nextOrder[idx] = trimmed
            ws.bookmarkSectionOrder = nextOrder
            if var map = ws.bookmarkSectionByPath {
                for (path, section) in map where section == oldTitle {
                    map[path] = trimmed
                }
                ws.bookmarkSectionByPath = map
            }
        }
    }

    /// Removes a section header without deleting any bookmarks (moves them back to ungrouped).
    public func deleteBookmarkSection(title: String) {
        guard let order = activeWorkspace.bookmarkSectionOrder,
              order.contains(title) else { return }
        mutateWorkspace { ws in
            let nextOrder = (ws.bookmarkSectionOrder ?? []).filter { $0 != title }
            ws.bookmarkSectionOrder = nextOrder.isEmpty ? nil : nextOrder
            if var map = ws.bookmarkSectionByPath {
                map = map.filter { $0.value != title }
                ws.bookmarkSectionByPath = map.isEmpty ? nil : map
            }
        }
    }

    public func moveBookmark(path: String, toSection targetSection: String?, atIndex insertionIndex: Int) {
        let normalized = DirectoryHistory.normalize(path)
        guard activeWorkspace.pinnedFolders.contains(normalized) else { return }
        let resolvedSection: String? = targetSection.flatMap { title in
            (activeWorkspace.bookmarkSectionOrder ?? []).contains(title) ? title : nil
        }

        var groups = activeWorkspace.groupedBookmarks()
        if resolvedSection == nil && !groups.contains(where: { $0.title == nil }) {
            groups.insert(BookmarkGroup(title: nil, paths: []), at: 0)
        }

        var sourceGroupIdx: Int?
        var sourceItemIdx: Int?
        for (gi, group) in groups.enumerated() {
            if let ii = group.paths.firstIndex(of: normalized) {
                sourceGroupIdx = gi
                sourceItemIdx = ii
                break
            }
        }
        guard let sgi = sourceGroupIdx, let sii = sourceItemIdx,
              let tgi = groups.firstIndex(where: { $0.title == resolvedSection }) else { return }

        var srcPaths = groups[sgi].paths
        srcPaths.remove(at: sii)
        groups[sgi] = BookmarkGroup(title: groups[sgi].title, paths: srcPaths)

        var dstPaths = groups[tgi].paths
        let clamped = min(max(0, insertionIndex), dstPaths.count + (sgi == tgi ? 1 : 0))
        let dest = (sgi == tgi && clamped > sii) ? clamped - 1 : min(clamped, dstPaths.count)
        guard !(sgi == tgi && dest == sii) else { return }
        dstPaths.insert(normalized, at: dest)
        groups[tgi] = BookmarkGroup(title: groups[tgi].title, paths: dstPaths)

        // Drop empty ungrouped placeholder only if named sections still exist.
        if groups.count > 1 {
            groups.removeAll { $0.title == nil && $0.paths.isEmpty }
        }
        mutateWorkspace { ws in
            ws.rebuildBookmarks(from: groups)
        }
    }

    @discardableResult
    public func addPinnedFolders(_ paths: [String], at index: Int? = nil, toSection targetSection: String?) -> Int {
        let resolvedSection: String? = targetSection.flatMap { title in
            (activeWorkspace.bookmarkSectionOrder ?? []).contains(title) ? title : nil
        }
        var existingFlat = Set(activeWorkspace.pinnedFolders.map(DirectoryHistory.normalize))
        var groups = activeWorkspace.groupedBookmarks()
        if resolvedSection == nil && !groups.contains(where: { $0.title == nil }) {
            groups.insert(BookmarkGroup(title: nil, paths: []), at: 0)
        }
        guard let tgi = groups.firstIndex(where: { $0.title == resolvedSection }) else { return 0 }

        var targetPaths = groups[tgi].paths
        var insertAt = min(max(0, index ?? targetPaths.count), targetPaths.count)
        var added = 0
        for raw in paths {
            let normalized = DirectoryHistory.normalize(raw)
            guard !existingFlat.contains(normalized) else { continue }
            existingFlat.insert(normalized)
            targetPaths.insert(normalized, at: insertAt)
            insertAt += 1
            added += 1
        }
        guard added > 0 else { return 0 }
        groups[tgi] = BookmarkGroup(title: groups[tgi].title, paths: targetPaths)
        mutateWorkspace { ws in
            ws.rebuildBookmarks(from: groups)
        }
        return added
    }
}
