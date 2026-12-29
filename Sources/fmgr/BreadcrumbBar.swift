import AppKit
import FmgrCore

@MainActor
final class BreadcrumbBar: NSView {
    var onNavigate: ((String) -> Void)?
    var onClickEmptySpace: (() -> Void)?
    var showsWellChrome = false

    private let scrollView = BreadcrumbScrollView()
    private let stack = NSStackView()
    private var segments: [String] = []

    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func setPath(_ rawPath: String) {
        let normalized = DirectoryHistory.normalize(rawPath)
        let home = DirectoryHistory.normalize(NSHomeDirectory())
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        segments = []

        let items: [(title: String, symbol: String?, path: String)]
        if normalized == home {
            items = [("~", "house.fill", home)]
        } else if normalized.hasPrefix(home + "/") {
            let relative = String(normalized.dropFirst(home.count + 1))
            var built = [(title: "~", symbol: Optional("house.fill"), path: home)]
            var running = home
            for component in relative.split(separator: "/").map(String.init) {
                running = (running as NSString).appendingPathComponent(component)
                built.append((title: component, symbol: nil, path: running))
            }
            items = built
        } else {
            var built = [(title: "/", symbol: Optional("internaldrive"), path: "/")]
            if normalized != "/" {
                var running = ""
                for component in normalized.split(separator: "/").map(String.init) {
                    running += "/\(component)"
                    built.append((title: component, symbol: nil, path: running))
                }
            }
            items = built
        }

        for (index, item) in items.enumerated() {
            if index > 0 {
                let chevron = NSImageView()
                chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
                chevron.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .semibold)
                chevron.contentTintColor = .tertiaryLabelColor
                stack.addArrangedSubview(chevron)
            }
            let button = SegmentButton()
            button.isBordered = false
            button.setButtonType(.momentaryChange)
            button.translatesAutoresizingMaskIntoConstraints = false
            if let symbol = item.symbol {
                button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: item.title)
                button.imagePosition = .imageOnly
                button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
            } else {
                button.title = item.title
                button.font = .systemFont(ofSize: 11.5, weight: index == items.count - 1 ? .semibold : .regular)
            }
            button.contentTintColor = index == items.count - 1 ? .labelColor : .secondaryLabelColor
            button.toolTip = item.path
            button.tag = index
            button.target = self
            button.action = #selector(segmentClicked(_:))
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            button.heightAnchor.constraint(equalToConstant: 24).isActive = true
            segments.append(item.path)
            stack.addArrangedSubview(button)
        }

        layoutSubtreeIfNeeded()
        if let doc = scrollView.documentView {
            let maxX = max(0, doc.frame.width - scrollView.contentView.bounds.width)
            scrollView.contentView.scroll(to: NSPoint(x: maxX, y: 0))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    private func setup() {
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = false

        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.wantsLayer = true
        scrollView.layer?.masksToBounds = true
        scrollView.onClickEmptySpace = { [weak self] in self?.onClickEmptySpace?() }
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        stack.orientation = .horizontal
        stack.spacing = 3
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        stack.translatesAutoresizingMaskIntoConstraints = false

        scrollView.documentView = stack
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            stack.heightAnchor.constraint(equalTo: scrollView.contentView.heightAnchor),
        ])
    }

    override func mouseDown(with event: NSEvent) {
        onClickEmptySpace?()
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        if showsWellChrome {
            FmgrTheme.applyRecessedWell(layer, cornerRadius: 6, borderWidth: 0.5, appearance: effectiveAppearance)
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
            layer?.borderWidth = 0
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    @objc private func segmentClicked(_ sender: NSButton) {
        guard segments.indices.contains(sender.tag) else { return }
        onNavigate?(segments[sender.tag])
    }
}

@MainActor
private final class BreadcrumbScrollView: NSScrollView {
    var onClickEmptySpace: (() -> Void)?
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {
        onClickEmptySpace?()
    }
}

@MainActor
private final class SegmentButton: NSButton {
    override var mouseDownCanMoveWindow: Bool { false }
}
