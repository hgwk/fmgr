import AppKit
import FmgrCore

enum QuickJumpPathCompletion {
    static func candidates(for rawQuery: String) -> [JumpCandidate] {
        let expanded = (rawQuery as NSString).expandingTildeInPath
        let engine = LocalFileSystemEngine()
        var built: [JumpCandidate] = []
        let exactURL = URL(fileURLWithPath: expanded)
        let exactNormalized = DirectoryHistory.normalize(expanded)

        if engine.directoryExists(at: exactURL) {
            built.append(JumpCandidate(
                path: exactNormalized,
                title: DirectoryHistory.displayTitle(for: exactNormalized),
                subtitle: VisitHistory.compactPath(exactNormalized),
                source: .directPath,
                score: 1000
            ))
        }

        let parentURL: URL
        let prefixFilter: String
        if rawQuery.hasSuffix("/") || engine.directoryExists(at: exactURL) {
            parentURL = exactURL
            prefixFilter = ""
        } else {
            parentURL = exactURL.deletingLastPathComponent()
            prefixFilter = exactURL.lastPathComponent.lowercased()
        }

        if let children = try? engine.childDirectories(of: parentURL, includeHidden: prefixFilter.hasPrefix(".")) {
            let filtered = children.filter { url in
                prefixFilter.isEmpty || url.lastPathComponent.lowercased().contains(prefixFilter)
            }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

            for child in filtered.prefix(20) {
                let path = DirectoryHistory.normalize(child.path)
                if path == exactNormalized { continue }
                built.append(JumpCandidate(
                    path: path,
                    title: child.lastPathComponent,
                    subtitle: VisitHistory.compactPath(parentURL.path),
                    source: .childDirectory,
                    score: 500
                ))
            }
        }
        return built
    }
}

@MainActor
final class QuickJumpRowView: NSTableCellView {
    private let icon = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let subtitleField = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        icon.translatesAutoresizingMaskIntoConstraints = false
        titleField.font = .systemFont(ofSize: 13, weight: .medium)
        titleField.lineBreakMode = .byTruncatingMiddle
        titleField.translatesAutoresizingMaskIntoConstraints = false
        subtitleField.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        subtitleField.textColor = .tertiaryLabelColor
        subtitleField.lineBreakMode = .byTruncatingHead
        subtitleField.translatesAutoresizingMaskIntoConstraints = false

        addSubview(icon)
        addSubview(titleField)
        addSubview(subtitleField)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            titleField.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            titleField.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            titleField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            subtitleField.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            subtitleField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 1),
            subtitleField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func configure(candidate: JumpCandidate) {
        let symbol: String
        switch candidate.source {
        case .pinned: symbol = "pin.fill"
        case .history: symbol = "clock"
        case .directPath: symbol = "arrow.right.circle.fill"
        case .childDirectory: symbol = "folder"
        }
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.contentTintColor = candidate.source == .pinned || candidate.source == .directPath
            ? .controlAccentColor
            : .secondaryLabelColor
        titleField.stringValue = candidate.title
        subtitleField.stringValue = candidate.subtitle
    }
}
