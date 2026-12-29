import AppKit
import FmgrCore

struct BookmarkBadgeState: Equatable {
    let markTag: String?
    let resolvedColor: String?

    init(markTag: String?, resolvedColor: String? = nil) {
        self.markTag = markTag
        self.resolvedColor = resolvedColor
    }
}

@MainActor
enum BookmarkBadgeSupport {
    private static let green = adaptive(dark: .systemGreen, light: NSColor(hex: 0x1E7A38))
    private static let orange = adaptive(dark: .systemOrange, light: NSColor(hex: 0xB84E00))
    private static let red = adaptive(dark: .systemRed, light: NSColor(hex: 0xC9342B))
    private static let mint = adaptive(dark: .systemMint, light: NSColor(hex: 0x007F6E))
    private static let purple = adaptive(dark: .systemPurple, light: NSColor(hex: 0x6F42C1))
    private static let pink = adaptive(dark: .systemPink, light: NSColor(hex: 0xC2366F))

    static func color(forResolved resolved: String) -> NSColor {
        let key = BookmarkMarkColor.normalize(resolved) ?? "gray"
        if key.hasPrefix("#"), key.count == 7,
           let value = UInt32(key.dropFirst(), radix: 16) {
            return NSColor(hex: value)
        }
        switch key {
        case "cobalt": return FmgrTheme.cobalt
        case "green": return green
        case "orange": return orange
        case "red": return red
        case "mint": return mint
        case "purple": return purple
        case "pink": return pink
        default: return FmgrTheme.secondaryInk
        }
    }

    static func markColor(for tag: String, itemColor: String? = nil, tagColors: [String: String]? = nil) -> NSColor {
        let resolved = BookmarkMarkColor.resolved(tag: tag, itemColor: itemColor, tagColors: tagColors)
        return color(forResolved: resolved)
    }

    static func tintColor(for backgroundStyle: NSView.BackgroundStyle) -> NSColor {
        backgroundStyle == .emphasized
            ? NSColor.white.withAlphaComponent(0.95)
            : FmgrTheme.cobalt.withAlphaComponent(0.88)
    }

    static func badgeStates(for workspace: WorkspaceState, tagColors: [String: String]?) -> [String: BookmarkBadgeState] {
        var result: [String: BookmarkBadgeState] = [:]
        for path in workspace.pinnedFolders {
            let key = RecentChangeTracker.canonicalKey(path)
            if let mark = workspace.bookmarkMark(for: path) {
                let resolved = BookmarkMarkColor.resolved(tag: mark.tag, itemColor: mark.color, tagColors: tagColors)
                result[key] = BookmarkBadgeState(markTag: mark.tag, resolvedColor: resolved)
            } else {
                result[key] = BookmarkBadgeState(markTag: nil, resolvedColor: nil)
            }
        }
        return result
    }

    private static func adaptive(dark: NSColor, light: NSColor) -> NSColor {
        NSColor(name: nil) { @Sendable app in
            let m = app.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
            return (m == .darkAqua || m == .vibrantDark) ? dark : light
        }
    }
}

/// Compact reusable `[star.fill] [6x6 mark dot]` indicator for List, Column, and Grid views.
@MainActor
final class BookmarkIndicatorView: NSView {
    private let starView = NSImageView()
    private let markDot = NSView()
    private let starSize: CGFloat
    private var starWidthConstraint: NSLayoutConstraint!
    private var dotWidthConstraint: NSLayoutConstraint!
    private var dotGapConstraint: NSLayoutConstraint!
    private var currentState: BookmarkBadgeState?
    private var currentBackgroundStyle: NSView.BackgroundStyle = .normal

    init(pointSize: CGFloat = 9.5) {
        self.starSize = pointSize + 1.5
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)

        starView.image = NSImage(systemSymbolName: "star.fill", accessibilityDescription: "Bookmarked")
        starView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        starView.setContentHuggingPriority(.required, for: .horizontal)
        starView.setContentCompressionResistancePriority(.required, for: .horizontal)
        starView.translatesAutoresizingMaskIntoConstraints = false

        markDot.wantsLayer = true
        markDot.layer?.cornerRadius = 3
        markDot.translatesAutoresizingMaskIntoConstraints = false

        addSubview(starView)
        addSubview(markDot)
        starWidthConstraint = starView.widthAnchor.constraint(equalToConstant: 0)
        dotWidthConstraint = markDot.widthAnchor.constraint(equalToConstant: 0)
        dotGapConstraint = starView.trailingAnchor.constraint(equalTo: markDot.leadingAnchor, constant: 0)
        NSLayoutConstraint.activate([
            starView.leadingAnchor.constraint(equalTo: leadingAnchor),
            starView.centerYAnchor.constraint(equalTo: centerYAnchor),
            starWidthConstraint,
            starView.heightAnchor.constraint(equalToConstant: pointSize + 2.5),
            dotGapConstraint,
            markDot.centerYAnchor.constraint(equalTo: centerYAnchor),
            markDot.trailingAnchor.constraint(equalTo: trailingAnchor),
            dotWidthConstraint,
            markDot.heightAnchor.constraint(equalToConstant: 6),
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    @discardableResult
    func configure(state: BookmarkBadgeState?, backgroundStyle: NSView.BackgroundStyle = .normal) -> CGFloat {
        currentState = state
        currentBackgroundStyle = backgroundStyle
        guard let state else {
            isHidden = true; toolTip = nil
            starWidthConstraint.constant = 0
            markDot.isHidden = true; dotWidthConstraint.constant = 0; dotGapConstraint.constant = 0
            return 0
        }
        isHidden = false
        starWidthConstraint.constant = starSize
        if let tag = state.markTag, !tag.isEmpty {
            let cap = tag.capitalized
            toolTip = "Bookmarked · \(cap)"
            starView.setAccessibilityLabel("Bookmarked, \(cap)")
            markDot.isHidden = false
            dotWidthConstraint.constant = 6
            dotGapConstraint.constant = -3
            refreshColors()
            return starSize + 3 + 6
        }
        toolTip = "Bookmarked"
        starView.setAccessibilityLabel("Bookmarked")
        markDot.isHidden = true
        dotWidthConstraint.constant = 0
        dotGapConstraint.constant = 0
        refreshColors()
        return starSize
    }

    func updateBackgroundStyle(_ style: NSView.BackgroundStyle) {
        currentBackgroundStyle = style
        refreshColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        let app = effectiveAppearance
        let isEmphasized = currentBackgroundStyle == .emphasized
        starView.contentTintColor = BookmarkBadgeSupport.tintColor(for: currentBackgroundStyle)
        guard let tag = currentState?.markTag, !tag.isEmpty else { return }
        let resolved = currentState?.resolvedColor ?? BookmarkMarkColor.defaultPreset(forTag: tag)
        if isEmphasized && resolved == "cobalt" {
            markDot.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.95).cgColor
            markDot.layer?.borderWidth = 0
        } else {
            markDot.layer?.backgroundColor = FmgrTheme.cgColor(BookmarkBadgeSupport.color(forResolved: resolved), for: app)
            markDot.layer?.borderWidth = isEmphasized ? 1.0 : 0
            markDot.layer?.borderColor = isEmphasized ? NSColor.white.withAlphaComponent(0.9).cgColor : nil
        }
    }
}

extension PaneViewController {
    func syncBookmarkedKeys(from workspace: WorkspaceState) {
        let states = BookmarkBadgeSupport.badgeStates(for: workspace, tagColors: session.snapshot.bookmarkMarkColors)
        listVC.setBookmarkStates(states)
        columnVC.setBookmarkStates(states)
        gridVC.setBookmarkStates(states)
    }
}
