import AppKit

struct SubtreeHit {
    let url: URL
    let name: String
    let relativePath: String
    let modifiedAt: Date?
}

@MainActor
final class SubtreeSearchTableView: NSTableView {
    var onKeyAction: ((NSEvent) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if onKeyAction?(event) == true { return }
        super.keyDown(with: event)
    }
}

@MainActor
final class SubtreeHitRowView: NSView {
    init(hit: SubtreeHit, timestamp: String) {
        super.init(frame: .zero)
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
