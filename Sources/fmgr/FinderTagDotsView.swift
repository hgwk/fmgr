import AppKit
import FmgrCore

extension FinderTagColor {
    var nsColor: NSColor {
        switch self {
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .gray: return .systemGray
        }
    }
}

/// Up to three small overlapping Finder tag dots. Has no width when there is nothing to show.
@MainActor
final class FinderTagDotsView: NSView {
    private static let diameter: CGFloat = 6
    private static let step: CGFloat = 4
    private static let ring: CGFloat = 0.5
    private var dots: [FinderTagColor?] = []

    /// White outlines keep the dots readable on the accent-colored selection.
    var isOnSelection = false {
        didSet { if isOnSelection != oldValue { needsDisplay = true } }
    }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        isHidden = true
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func configure(tags: [FinderTag]) {
        isHidden = tags.isEmpty
        let names = tags.map(\.name).joined(separator: ", ")
        toolTip = tags.isEmpty ? nil : "Tags: \(names)"
        setAccessibilityLabel(toolTip)
        let newDots = FinderTags.dots(for: tags)
        guard newDots != dots else { return }
        dots = newDots
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize {
        guard !dots.isEmpty else { return .zero }
        let edge = Self.diameter + Self.ring * 2
        return NSSize(width: edge + CGFloat(dots.count - 1) * Self.step, height: edge)
    }

    override func draw(_ dirtyRect: NSRect) {
        for (index, color) in dots.enumerated() {
            let outer = outerRect(at: index)
            let dot = outer.insetBy(dx: Self.ring, dy: Self.ring)
            NSGraphicsContext.saveGraphicsState()
            if !isOnSelection, index + 1 < dots.count {
                // Leaving out the next dot and its ring lets the real background show between the two.
                let visible = NSBezierPath(rect: bounds)
                visible.appendOval(in: outerRect(at: index + 1))
                visible.windingRule = .evenOdd
                visible.addClip()
            }
            if let color {
                if isOnSelection {
                    NSColor.white.setFill()
                    NSBezierPath(ovalIn: outer).fill()
                }
                color.nsColor.setFill()
                NSBezierPath(ovalIn: dot).fill()
            } else {
                (isOnSelection ? NSColor.white : .secondaryLabelColor).setStroke()
                let hollow = NSBezierPath(ovalIn: dot.insetBy(dx: 0.5, dy: 0.5))
                hollow.lineWidth = 1
                hollow.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func outerRect(at index: Int) -> NSRect {
        let edge = Self.diameter + Self.ring * 2
        return NSRect(x: CGFloat(index) * Self.step, y: (bounds.height - edge) / 2, width: edge, height: edge)
    }
}
