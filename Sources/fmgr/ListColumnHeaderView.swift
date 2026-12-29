import AppKit

/// Omnibox-styled rounded pill NSTableHeaderView preserving native click-to-sort and drag-to-resize.
/// Pill sits in the top 30pt of a 36pt header so row 0 always starts with a clean 6pt gap below it.
@MainActor
final class ListColumnHeaderView: NSTableHeaderView {
    static let height: CGFloat = 36
    static let pillHeight: CGFloat = 30
    static let horizontalInset: CGFloat = 6

    override init(frame frameRect: NSRect) {
        var sized = frameRect
        sized.size.height = Self.height
        super.init(frame: sized)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    nonisolated override var isFlipped: Bool { true }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if let clip = superview as? NSClipView {
            clip.drawsBackground = false
            clip.backgroundColor = .clear
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(NSSize(width: newSize.width, height: Self.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        let appearance = effectiveAppearance
        let pillWidth = max(0, bounds.width - Self.horizontalInset * 2)
        guard pillWidth > 0 else { return }

        let pillRect = NSRect(x: Self.horizontalInset, y: 0, width: pillWidth, height: Self.pillHeight)
        let strokeRect = pillRect.insetBy(dx: 0.25, dy: 0.25)
        let pillPath = NSBezierPath(roundedRect: strokeRect, xRadius: 7, yRadius: 7)

        appearance.performAsCurrentDrawingAppearance {
            FmgrTheme.wellFill.setFill()
            pillPath.fill()
            FmgrTheme.hairline.setStroke()
            pillPath.lineWidth = 0.5
            pillPath.stroke()
        }

        guard let tableView else { return }
        let columns = tableView.tableColumns
        let activeSort = tableView.sortDescriptors.first
        let activeKey = activeSort?.key
        let ascending = activeSort?.ascending ?? true

        NSGraphicsContext.saveGraphicsState()
        pillPath.addClip()

        for (idx, column) in columns.enumerated() {
            let rect = headerRect(ofColumn: idx)
            guard rect.width > 0 else { continue }
            let isSorted = activeKey != nil && column.sortDescriptorPrototype?.key == activeKey
            drawColumn(
                column,
                in: NSRect(x: rect.minX, y: 0, width: rect.width, height: Self.pillHeight),
                isSorted: isSorted,
                ascending: ascending,
                isFirst: idx == 0,
                isLast: idx == columns.count - 1,
                appearance: appearance
            )
        }

        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawColumn(
        _ column: NSTableColumn,
        in rect: NSRect,
        isSorted: Bool,
        ascending: Bool,
        isFirst: Bool,
        isLast: Bool,
        appearance: NSAppearance
    ) {
        let labelColor = isSorted ? FmgrTheme.accentText : FmgrTheme.secondaryInk
        let font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: labelColor,
        ]
        let title = column.title as NSString
        let textSize = title.size(withAttributes: attrs)
        let alignRight = column.headerCell.alignment == .right
        let chevronSpace: CGFloat = isSorted ? 14 : 0
        let leftPad: CGFloat = isFirst ? 12 : 10
        let rightPad: CGFloat = isLast ? 12 : 10

        var textX: CGFloat
        var chevronX: CGFloat?
        if alignRight {
            let rightEdge = rect.maxX - rightPad
            textX = rightEdge - textSize.width
            if isSorted {
                chevronX = textX - 13
            }
        } else {
            textX = rect.minX + leftPad
            if isSorted {
                let candidate = textX + textSize.width + 5
                if candidate + 10 <= rect.maxX - rightPad {
                    chevronX = candidate
                }
            }
        }

        let maxTextWidth = max(0, rect.width - leftPad - rightPad - chevronSpace)
        let drawWidth = min(textSize.width, maxTextWidth)
        let drawRect = NSRect(
            x: max(rect.minX + 4, textX),
            y: (rect.height - textSize.height) / 2,
            width: drawWidth,
            height: textSize.height
        )

        appearance.performAsCurrentDrawingAppearance {
            title.draw(with: drawRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
            if let chevronX,
               let symbol = NSImage(
                   systemSymbolName: ascending ? "chevron.up" : "chevron.down",
                   accessibilityDescription: nil
               )?.withSymbolConfiguration(.init(pointSize: 8.5, weight: .semibold)) {
                let tinted = symbol.tinted(with: FmgrTheme.accentText)
                let symSize = NSSize(width: 9, height: 9)
                let symRect = NSRect(
                    x: chevronX,
                    y: (rect.height - symSize.height) / 2,
                    width: symSize.width,
                    height: symSize.height
                )
                tinted.draw(in: symRect)
            }
            if !isLast {
                let sepRect = NSRect(x: rect.maxX - 0.25, y: (rect.height - 12) / 2, width: 0.5, height: 12)
                FmgrTheme.hairline.setFill()
                sepRect.fill()
            }
        }
    }
}

private extension NSImage {
    func tinted(with color: NSColor) -> NSImage {
        let img = NSImage(size: size, flipped: false) { rect in
            self.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        img.isTemplate = false
        return img
    }
}
