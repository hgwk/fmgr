import AppKit

@MainActor
final class PaneCardView: NSView {
    private var isSplitMode = false
    private var isActiveHighlight = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func setSplitAppearance(splitEnabled: Bool, isActive: Bool) {
        isSplitMode = splitEnabled
        isActiveHighlight = isActive
        applyAppearance()
        needsDisplay = true
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        applyAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearance()
        needsDisplay = true
    }

    private func applyAppearance() {
        guard let layer else { return }
        guard isSplitMode else {
            layer.backgroundColor = NSColor.clear.cgColor
            layer.borderWidth = 0
            layer.borderColor = nil
            layer.cornerRadius = 0
            layer.masksToBounds = false
            return
        }
        let app = effectiveAppearance
        layer.cornerRadius = 12
        layer.masksToBounds = true
        if isActiveHighlight {
            layer.backgroundColor = FmgrTheme.cgColor(FmgrTheme.splitPaneActiveFill, for: app)
            layer.borderWidth = 1.0
            layer.borderColor = FmgrTheme.cgColor(FmgrTheme.splitPaneActiveBorder, for: app)
        } else {
            layer.backgroundColor = FmgrTheme.cgColor(FmgrTheme.splitPaneInactiveFill, for: app)
            layer.borderWidth = 0.5
            layer.borderColor = FmgrTheme.cgColor(FmgrTheme.splitPaneInactiveBorder, for: app)
        }
    }
}

@MainActor
final class ChassisBarView: NSView {
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); wantsLayer = true }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    nonisolated override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.clear.cgColor }
}

@MainActor
final class PaneRootView: NSView {
    var onClickInside: (() -> Void)?
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); wantsLayer = true }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    nonisolated override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.clear.cgColor }
    override func mouseDown(with event: NSEvent) { onClickInside?(); super.mouseDown(with: event) }
}
