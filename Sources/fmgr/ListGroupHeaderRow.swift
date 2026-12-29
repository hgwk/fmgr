import AppKit
import FmgrCore

/// Transparent non-selectable group header row for Finder-style date sections in List View.
@MainActor
final class ListGroupRowView: NSTableRowView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        selectionHighlightStyle = .none
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override var isEmphasized: Bool {
        get { false }
        set {}
    }

    override func drawBackground(in dirtyRect: NSRect) {
        // Keep transparent so the frosted/canvas surface shows cleanly.
    }

    override func drawSelection(in dirtyRect: NSRect) {
        // Group headers are never selectable.
    }
}

/// Full-width section header cell showing bucket title, subtle count, and bottom hairline.
@MainActor
final class ListGroupHeaderCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("dateGroupHeader")
    static let rowHeight: CGFloat = 28

    private let titleLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let hairline = FmgrTheme.hairlineView(horizontal: true)

    init() {
        super.init(frame: .zero)
        self.identifier = Self.identifier
        titleLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        titleLabel.textColor = FmgrTheme.secondaryInk
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        countLabel.font = FmgrTheme.monoDigit(size: 10.5, weight: .medium)
        countLabel.textColor = FmgrTheme.secondaryInk.withAlphaComponent(0.75)
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(countLabel)
        addSubview(hairline)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            titleLabel.bottomAnchor.constraint(equalTo: hairline.topAnchor, constant: -4),

            countLabel.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            countLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
            countLabel.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),

            hairline.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            hairline.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            hairline.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func configure(title: String, count: Int) {
        titleLabel.stringValue = title
        countLabel.stringValue = "\(count)"
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("\(title), \(count) \(count == 1 ? "item" : "items")")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        titleLabel.textColor = FmgrTheme.secondaryInk
        countLabel.textColor = FmgrTheme.secondaryInk.withAlphaComponent(0.75)
        hairline.needsDisplay = true
    }
}

extension ListViewController {
    func entry(atRow row: Int) -> FileEntry? {
        guard rows.indices.contains(row) else { return nil }
        return rows[row].entry
    }

    func isHeaderRow(_ row: Int) -> Bool {
        guard rows.indices.contains(row) else { return false }
        if case .header = rows[row] { return true }
        return false
    }

    func rowIndex(forEntryWhere predicate: (FileEntry) -> Bool) -> Int? {
        rows.firstIndex { item in
            guard let entry = item.entry else { return false }
            return predicate(entry)
        }
    }

    func entryRowIndexes() -> IndexSet {
        IndexSet(rows.indices.filter { rows[$0].entry != nil })
    }

    func nextSelectableRow(from current: Int, delta: Int) -> Int? {
        let step = delta >= 0 ? 1 : -1
        var cursor: Int
        if current < 0 {
            cursor = step > 0 ? 0 : rows.count - 1
        } else {
            cursor = current + step
        }
        while rows.indices.contains(cursor) {
            if rows[cursor].entry != nil { return cursor }
            cursor += step
        }
        return nil
    }

    func selectPaths(_ paths: [String]) {
        let wanted = Set(paths.map(SelectionPatternMatcher.canonicalPathKey))
        let indexes = IndexSet(rows.indices.filter { row in
            guard let entry = rows[row].entry else { return false }
            return wanted.contains(SelectionPatternMatcher.canonicalPathKey(entry.path))
        })
        isUpdatingSelection = true
        tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        if let first = indexes.first { tableView.scrollRowToVisible(first) }
        isUpdatingSelection = false
        onSelectionChange?(selectedEntries())
    }
}
