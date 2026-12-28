import AppKit
import FmgrCore

@MainActor
enum HistoryPanelFormatting {
    static let dateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        return fmt
    }()
}

@MainActor
final class HistoryTableView: NSTableView {
    var onKeyAction: ((NSEvent) -> Bool)?
    override func keyDown(with event: NSEvent) {
        if onKeyAction?(event) == true { return }
        super.keyDown(with: event)
    }
}

@MainActor
final class HistoryRowView: NSView {
    init(entry: VisitEntry, timestamp: String) {
        super.init(frame: .zero)
        toolTip = entry.path
        let icon = NSImageView(image: NSImage(systemSymbolName: "folder", accessibilityDescription: nil)!)
        icon.contentTintColor = FmgrTheme.secondaryInk
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        icon.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: DirectoryHistory.displayTitle(for: entry.path))
        title.font = .systemFont(ofSize: 12.5, weight: .medium)
        title.lineBreakMode = .byTruncatingMiddle

        let path = NSTextField(labelWithString: VisitHistory.compactPath(entry.path))
        path.font = FmgrTheme.monoDigit(size: 10)
        path.textColor = FmgrTheme.secondaryInk
        path.lineBreakMode = .byTruncatingHead

        let textStack = NSStackView(views: [title, path])
        textStack.orientation = .vertical; textStack.alignment = .leading; textStack.spacing = 1
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let count = NSTextField(labelWithString: "×\(entry.count)")
        count.font = FmgrTheme.monoDigit(size: 10.5, weight: .semibold)
        count.textColor = FmgrTheme.accentText
        count.setContentHuggingPriority(.required, for: .horizontal)
        count.translatesAutoresizingMaskIntoConstraints = false

        let time = NSTextField(labelWithString: timestamp)
        time.font = FmgrTheme.monoDigit(size: 10.5)
        time.textColor = FmgrTheme.secondaryInk
        time.setContentHuggingPriority(.required, for: .horizontal)
        time.translatesAutoresizingMaskIntoConstraints = false

        for sub in [icon, textStack, count, time] { addSubview(sub) }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            textStack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: count.leadingAnchor, constant: -10),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            count.trailingAnchor.constraint(equalTo: time.leadingAnchor, constant: -10),
            count.centerYAnchor.constraint(equalTo: centerYAnchor),
            time.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            time.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
}
