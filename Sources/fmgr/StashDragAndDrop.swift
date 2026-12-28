import AppKit

extension StashTrayView {
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !FileDropHandler.readFileURLs(from: sender).isEmpty else { return [] }
        isDropHighlighted = true; refreshAppearance()
        return .link
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !FileDropHandler.readFileURLs(from: sender).isEmpty else { return [] }
        return .link
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        isDropHighlighted = false; refreshAppearance()
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isDropHighlighted = false; refreshAppearance()
        let urls = FileDropHandler.readFileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onAddURLs?(urls)
        return true
    }
}

@MainActor
final class StashDragAllView: NSView, NSDraggingSource {
    var urls: [URL] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 4
        let label = NSTextField(labelWithString: "Drag All")
        label.font = .systemFont(ofSize: 9.5, weight: .semibold)
        label.textColor = FmgrTheme.accentText
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 1.5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1.5),
        ])
        toolTip = "Drag all existing stashed items to Finder, Mail, or another app"
        setAccessibilityElement(true)
        setAccessibilityRole(.handle)
        setAccessibilityLabel("Drag all stashed items")
        layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: effectiveAppearance)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: effectiveAppearance)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.copy, .move] : [.copy]
    }

    override func mouseDragged(with event: NSEvent) {
        guard !urls.isEmpty else { return }
        let items = urls.map { url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = IconCache.shared.icon(forPath: url.path, size: 24)
            item.setDraggingFrame(NSRect(x: 0, y: 0, width: 24, height: 24), contents: icon)
            return item
        }
        beginDraggingSession(with: items, event: event, source: self)
    }
}
