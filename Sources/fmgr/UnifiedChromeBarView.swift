import AppKit
import FmgrCore

/// Full-width 40pt navigation + omnibox strip sitting directly beneath TopTabStripView.
@MainActor
final class UnifiedChromeBarView: NSView {
    static let height: CGFloat = 40

    let sidebarButton = ChromeNeonToggleButton()
    let backButton = HistoryNavButton()
    let forwardButton = HistoryNavButton()
    let reloadButton = NSButton()
    let omnibox = OmniboxView()
    let viewModeControl = NeonViewModeSwitch()
    let hiddenButton = ChromeNeonToggleButton()
    let splitButton = ChromeNeonToggleButton()
    let inspectorButton = ChromeNeonToggleButton()

    var onToggleSidebar: (() -> Void)?
    var onBack: (() -> Void)?
    var onForward: (() -> Void)?
    var onJumpHistoryIndex: ((Int) -> Void)?
    var backEntriesProvider: (() -> [(index: Int, path: String)])?
    var forwardEntriesProvider: (() -> [(index: Int, path: String)])?
    var onReload: (() -> Void)?
    var onChangeViewMode: ((ViewMode) -> Void)?
    var onToggleHidden: (() -> Void)?
    var onToggleSplit: (() -> Void)?
    var onToggleInspector: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func update(
        path: String,
        isBookmarked: Bool,
        canGoBack: Bool,
        canGoForward: Bool,
        viewMode: ViewMode,
        showHidden: Bool,
        splitEnabled: Bool,
        inspectorVisible: Bool,
        sidebarVisible: Bool
    ) {
        omnibox.update(path: path, isBookmarked: isBookmarked)
        backButton.isEnabled = canGoBack
        forwardButton.isEnabled = canGoForward
        viewModeControl.setMode(viewMode)
        hiddenButton.image = NSImage(
            systemSymbolName: showHidden ? "eye" : "eye.slash",
            accessibilityDescription: "Toggle Hidden Files"
        )
        hiddenButton.setActive(showHidden)
        splitButton.setActive(splitEnabled)
        inspectorButton.setActive(inspectorVisible)
        sidebarButton.setActive(sidebarVisible)
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    private func setup() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true

        configureToggle(sidebarButton, symbol: "sidebar.left", tip: "Toggle Sidebar (⌃⌘S)", action: #selector(sidebarClicked))
        configureButton(backButton, symbol: "chevron.left", tip: "Back (⌘[) — hold or right-click for history", action: #selector(backClicked))
        configureButton(forwardButton, symbol: "chevron.right", tip: "Forward (⌘]) — hold or right-click for history", action: #selector(forwardClicked))
        backButton.entriesProvider = { [weak self] in self?.backEntriesProvider?() ?? [] }
        backButton.onSelectIndex = { [weak self] idx in self?.onJumpHistoryIndex?(idx) }
        forwardButton.entriesProvider = { [weak self] in self?.forwardEntriesProvider?() ?? [] }
        forwardButton.onSelectIndex = { [weak self] idx in self?.onJumpHistoryIndex?(idx) }
        configureButton(reloadButton, symbol: "arrow.clockwise", tip: "Reload (⌘R)", action: #selector(reloadClicked))
        configureToggle(hiddenButton, symbol: "eye.slash", tip: "Toggle Hidden Files (⇧⌘.)", action: #selector(hiddenClicked))
        configureToggle(splitButton, symbol: "rectangle.split.2x1", tip: "Toggle Dual Pane (⌘\\)", action: #selector(splitClicked))
        configureToggle(inspectorButton, symbol: "sidebar.right", tip: "Toggle Inspector (⌥⌘I)", action: #selector(inspectorClicked))

        viewModeControl.onSelectMode = { [weak self] mode in self?.onChangeViewMode?(mode) }

        omnibox.setContentHuggingPriority(.defaultLow, for: .horizontal)
        omnibox.setContentCompressionResistancePriority(.fittingSizeCompression, for: .horizontal)
        omnibox.widthAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true

        let row = NSStackView(views: [
            sidebarButton, backButton, forwardButton, reloadButton,
            omnibox,
            viewModeControl, hiddenButton, splitButton, inspectorButton,
        ])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.setCustomSpacing(10, after: sidebarButton)
        row.setCustomSpacing(10, after: reloadButton)
        row.setCustomSpacing(10, after: omnibox)
        row.translatesAutoresizingMaskIntoConstraints = false

        addSubview(row)

        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private func configureToggle(_ button: ChromeNeonToggleButton, symbol: String, tip: String, action: Selector) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        button.toolTip = tip
        button.target = self
        button.action = action
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    private func configureButton(_ button: NSButton, symbol: String, tip: String, action: Selector) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        button.isBordered = false
        button.bezelStyle = .toolbar
        button.contentTintColor = FmgrTheme.secondaryInk
        button.toolTip = tip
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    @objc private func sidebarClicked() { onToggleSidebar?() }
    @objc private func backClicked() { onBack?() }
    @objc private func forwardClicked() { onForward?() }
    @objc private func reloadClicked() { onReload?() }
    @objc private func hiddenClicked() { onToggleHidden?() }
    @objc private func splitClicked() { onToggleSplit?() }
    @objc private func inspectorClicked() { onToggleInspector?() }
}
