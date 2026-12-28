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

    override var wantsUpdateLayer: Bool { true }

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

/// Subtle bottom neon horizon indicator with horizontal fade mask so edges never clip abruptly.
@MainActor
final class ActivePaneNeonView: NSView {
    private let bloomLayer = CAGradientLayer()
    private let bloomFadeMask = CAGradientLayer()
    private let lineLayer = CAGradientLayer()
    private var isActive = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        bloomLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        bloomLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        bloomFadeMask.startPoint = CGPoint(x: 0.0, y: 0.5)
        bloomFadeMask.endPoint = CGPoint(x: 1.0, y: 0.5)
        bloomFadeMask.colors = [NSColor.clear.cgColor, NSColor.white.cgColor, NSColor.white.cgColor, NSColor.clear.cgColor]
        bloomFadeMask.locations = [0.0, 0.22, 0.78, 1.0]
        bloomLayer.mask = bloomFadeMask
        lineLayer.startPoint = CGPoint(x: 0.0, y: 0.5); lineLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        lineLayer.cornerRadius = 0.75
        layer?.addSublayer(bloomLayer); layer?.addSublayer(lineLayer)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func setActive(_ active: Bool, appearance: NSAppearance) {
        isActive = active
        isHidden = !active
        guard active else { return }
        let cobalt = FmgrTheme.activePaneLED
        let c100 = FmgrTheme.cgColor(cobalt, for: appearance)
        let c0 = FmgrTheme.cgColor(cobalt.withAlphaComponent(0), for: appearance)
        let bloomTop = FmgrTheme.cgColor(cobalt.withAlphaComponent(0.24), for: appearance)
        bloomLayer.colors = [bloomTop, c0]
        lineLayer.colors = [c0, c100, c100, c0]
        lineLayer.locations = [0.0, 0.20, 0.80, 1.0]
        lineLayer.shadowColor = c100
        lineLayer.shadowRadius = 7
        lineLayer.shadowOpacity = 0.65
        lineLayer.shadowOffset = .zero
    }

    override func layout() {
        super.layout()
        bloomLayer.frame = bounds
        bloomFadeMask.frame = bloomLayer.bounds
        lineLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1.5)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        setActive(isActive, appearance: effectiveAppearance)
    }
}

@MainActor
final class ChassisBarView: NSView {
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); wantsLayer = true }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.clear.cgColor }
}

@MainActor
final class PaneRootView: NSView {
    var onClickInside: (() -> Void)?
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); wantsLayer = true }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.clear.cgColor }
    override func mouseDown(with event: NSEvent) { onClickInside?(); super.mouseDown(with: event) }
}
