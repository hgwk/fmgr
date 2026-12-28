import Foundation

public struct TerminalAppOption: Equatable, Sendable {
    public let bundleID: String
    public let name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// Pure bundle-ID registry and fallback resolver for macOS terminal apps.
public enum TerminalAppOptions {
    public static let defaultBundleID = "com.apple.Terminal"

    public static let candidates: [TerminalAppOption] = [
        TerminalAppOption(bundleID: "com.apple.Terminal", name: "Terminal"),
        TerminalAppOption(bundleID: "com.mitchellh.ghostty", name: "Ghostty"),
        TerminalAppOption(bundleID: "com.googlecode.iterm2", name: "iTerm2"),
        TerminalAppOption(bundleID: "dev.warp.Warp-Stable", name: "Warp"),
        TerminalAppOption(bundleID: "net.kovidgoyal.kitty", name: "Kitty"),
        TerminalAppOption(bundleID: "org.alacritty", name: "Alacritty"),
        TerminalAppOption(bundleID: "com.github.wez.wezterm", name: "WezTerm"),
    ]

    public static func detected(urlProvider: (String) -> URL?) -> [TerminalAppOption] {
        candidates.filter { urlProvider($0.bundleID) != nil }
    }

    public static func resolveBundleID(preferred: String?, urlProvider: (String) -> URL?) -> String {
        if let preferred = preferred?.trimmingCharacters(in: .whitespacesAndNewlines),
           !preferred.isEmpty,
           urlProvider(preferred) != nil {
            return preferred
        }
        return defaultBundleID
    }
}
