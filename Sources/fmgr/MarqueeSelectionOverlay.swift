import AppKit

/// Covers the visible part of a scroll view during drag-to-select and clips the selection box to it.
/// Lives beside the document instead of inside it, so rows created while scrolling never cover the box.
@MainActor
final class MarqueeSelectionOverlay: NSView {
    private let box = MarqueeBoxView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true
        box.isHidden = true
        addSubview(box)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    nonisolated override var isFlipped: Bool { true }
    nonisolated override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ rect: NSRect) {
        box.frame = rect
        box.isHidden = false
    }
}

@MainActor
private final class MarqueeBoxView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    nonisolated override var wantsUpdateLayer: Bool { true }
    nonisolated override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: effectiveAppearance)
        FmgrTheme.applyHairlineBorder(layer, cornerRadius: 2, color: FmgrTheme.cobalt, borderWidth: 1, appearance: effectiveAppearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
