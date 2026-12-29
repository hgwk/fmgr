import AppKit

/// Soft horizontal cobalt neon underglow rendered beneath the active top tab pill.
@MainActor
final class TopTabNeonUnderglow: NSView {
    private let bloomLayer = CAGradientLayer()
    private let bloomMask = CAGradientLayer()
    private let lineLayer = CAGradientLayer()
    private var isActive = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        bloomLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        bloomLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        bloomMask.startPoint = CGPoint(x: 0.0, y: 0.5)
        bloomMask.endPoint = CGPoint(x: 1.0, y: 0.5)
        bloomMask.colors = [NSColor.clear.cgColor, NSColor.white.cgColor, NSColor.white.cgColor, NSColor.clear.cgColor]
        bloomMask.locations = [0.0, 0.22, 0.78, 1.0]
        bloomLayer.mask = bloomMask
        lineLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        lineLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        lineLayer.cornerRadius = 0.75
        layer?.addSublayer(bloomLayer)
        layer?.addSublayer(lineLayer)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    nonisolated override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func setActive(_ active: Bool, appearance: NSAppearance) {
        isActive = active
        isHidden = !active
        guard active else { return }
        let cobalt = FmgrTheme.activePaneLED
        let c100 = FmgrTheme.cgColor(cobalt, for: appearance)
        let c0 = FmgrTheme.cgColor(cobalt.withAlphaComponent(0), for: appearance)
        bloomLayer.colors = [FmgrTheme.cgColor(cobalt.withAlphaComponent(0.28), for: appearance), c0]
        lineLayer.colors = [c0, c100, c100, c0]
        lineLayer.locations = [0.0, 0.20, 0.80, 1.0]
        lineLayer.shadowColor = c100
        lineLayer.shadowRadius = 4.5
        lineLayer.shadowOpacity = 0.75
        lineLayer.shadowOffset = .zero
    }

    override func layout() {
        super.layout()
        bloomLayer.frame = bounds
        bloomMask.frame = bloomLayer.bounds
        lineLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1.5)
    }
}
