import AppKit

struct SubtreeHit {
    let url: URL
    let name: String
    let relativePath: String
    let modifiedAt: Date?
}

@MainActor
final class SubtreeSearchTableView: NSTableView {
    enum EmptyState {
        case idle
        case searching
        case noMatches

        var statusText: String {
            switch self {
            case .idle: return "Enter a name, extension, or recency filter"
            case .searching: return "Searching…"
            case .noMatches: return "No matches (path may not be Spotlight-indexed)"
            }
        }

        var overlayText: String {
            switch self {
            case .idle: return "Type a filename, extension, or pick a date filter"
            case .searching: return "Searching subfolders…"
            case .noMatches: return "No matching files found\n(this folder may not be Spotlight-indexed)"
            }
        }
    }

    var onKeyAction: ((NSEvent) -> Bool)?

    private let emptyLabel: NSTextField = {
        let label = NSTextField(wrappingLabelWithString: "")
        label.font = .systemFont(ofSize: 12.5)
        label.textColor = FmgrTheme.secondaryInk
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    func installEmptyState(in host: NSView, centeredIn scroll: NSScrollView) {
        host.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            emptyLabel.widthAnchor.constraint(lessThanOrEqualTo: scroll.widthAnchor, constant: -48),
        ])
        setEmptyState(.idle)
    }

    func setEmptyState(_ state: EmptyState?) {
        emptyLabel.stringValue = state?.overlayText ?? ""
        emptyLabel.isHidden = (state == nil)
        usesAlternatingRowBackgroundColors = (state == nil)
    }

    override func keyDown(with event: NSEvent) {
        if onKeyAction?(event) == true { return }
        super.keyDown(with: event)
    }
}

@MainActor
enum SubtreeSearchFormatting {
    static let dateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        return fmt
    }()
}

@MainActor
final class SubtreeHitRowView: NSView {
    init(hit: SubtreeHit, timestamp: String) {
        super.init(frame: .zero)
        toolTip = hit.url.path
        let icon = NSImageView(image: IconCache.shared.icon(forPath: hit.url.path, size: 18))
        icon.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: hit.name)
        title.font = .systemFont(ofSize: 12.5, weight: .medium)
        title.lineBreakMode = .byTruncatingMiddle

        let path = NSTextField(labelWithString: hit.relativePath)
        path.font = FmgrTheme.monoDigit(size: 10)
        path.textColor = FmgrTheme.secondaryInk
        path.lineBreakMode = .byTruncatingHead

        let stack = NSStackView(views: [title, path])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false

        let time = NSTextField(labelWithString: timestamp)
        time.font = FmgrTheme.monoDigit(size: 10.5)
        time.textColor = FmgrTheme.secondaryInk
        time.setContentHuggingPriority(.required, for: .horizontal)
        time.translatesAutoresizingMaskIntoConstraints = false

        for sub in [icon, stack, time] { addSubview(sub) }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            stack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: time.leadingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            time.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            time.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
}
