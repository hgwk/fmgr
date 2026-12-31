import AppKit
import FmgrCore

extension ListViewController {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { isHeaderRow(row) }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { !isHeaderRow(row) }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { isHeaderRow(row) ? ListGroupHeaderCellView.rowHeight : 26 }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        isHeaderRow(row) ? ListGroupRowView() : ClearTableRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        if case let .header(_, title, count) = rows[row] {
            let cell = (tableView.makeView(withIdentifier: ListGroupHeaderCellView.identifier, owner: self) as? ListGroupHeaderCellView)
                ?? ListGroupHeaderCellView()
            cell.configure(title: title, count: count)
            return cell
        }
        guard let colID = tableColumn?.identifier, let entry = rows[row].entry else { return nil }
        if colID == Self.nameColID {
            let cell = (tableView.makeView(withIdentifier: colID, owner: self) as? NameCellView)
                ?? NameCellView(identifier: colID)
            let changeKey = RecentChangeTracker.canonicalKey(entry.path)
            let isRecent = recentChangeKeys.contains(changeKey)
            let bmState = entry.isTraversableDirectory ? bookmarkStates[changeKey] : nil
            let isLocked = officeLockedKeys.contains(SidecarAndLockFilter.canonicalKey(entry.name))
            let badge = diffBadges[DirectoryDiff.canonicalKey(entry.name)]
            let vKey = VersionStackGrouper.canonicalPathKey(entry.path)
            cell.configure(entry: entry, isRecentlyChanged: isRecent, isOfficeLocked: isLocked, bookmarkState: bmState, diffBadge: badge, foldedVersionCount: foldedVersionCounts[vKey] ?? 0, isVersionStackExpanded: expandedVersionPaths.contains(vKey))
            cell.onToggleVersionStack = { [weak self] in self?.onToggleVersionStack?(entry) }
            return cell
        }
        let cell = (tableView.makeView(withIdentifier: colID, owner: self) as? NSTableCellView)
            ?? makeTextCell(identifier: colID, alignRight: colID == Self.sizeColID)
        switch colID {
        case Self.dateColID:
            cell.textField?.stringValue = entry.modifiedAt.map { dateFormatter.string(from: $0) } ?? "—"
        case Self.sizeColID:
            let folderSize = entry.isTraversableDirectory ? folderSizeProvider?(entry) : nil
            cell.textField?.stringValue = folderSize?.text ?? entry.size.map { sizeFormatter.string(fromByteCount: $0) } ?? "—"
            cell.toolTip = folderSize?.toolTip
        case Self.kindColID:
            cell.textField?.stringValue = entry.kind
        default:
            cell.textField?.stringValue = ""
        }
        cell.textField?.textColor = entry.isHidden ? .tertiaryLabelColor : .secondaryLabelColor
        return cell
    }

    /// Redraws the Size cells of `paths`, or of every folder, without touching the selection or scroll position.
    func reloadSizeColumn(paths: Set<String>? = nil) {
        let column = tableView.column(withIdentifier: Self.sizeColID)
        guard column >= 0 else { return }
        let indexes = IndexSet(rows.indices.filter { index in
            guard let entry = rows[index].entry, entry.isTraversableDirectory else { return false }
            return paths?.contains(entry.path) ?? true
        })
        if !indexes.isEmpty { tableView.reloadData(forRowIndexes: indexes, columnIndexes: IndexSet(integer: column)) }
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        guard tableColumn?.identifier == Self.nameColID else { return nil }
        return entry(atRow: row)?.name.precomposedStringWithCanonicalMapping
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdatingSelection else { return }
        onSelectionChange?(selectedEntries())
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard !isUpdatingSelection,
              let descriptor = tableView.sortDescriptors.first,
              let key = descriptor.key.flatMap(FileSortKey.init(rawValue:)) else { return }
        tableView.headerView?.needsDisplay = true
        onSortChange?(key, descriptor.ascending)
    }

    private func makeTextCell(identifier: NSUserInterfaceItemIdentifier, alignRight: Bool) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = identifier
        let field = NSTextField(labelWithString: "")
        field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        field.lineBreakMode = .byTruncatingTail
        field.alignment = alignRight ? .right : .left
        field.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(field)
        cell.textField = field
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
