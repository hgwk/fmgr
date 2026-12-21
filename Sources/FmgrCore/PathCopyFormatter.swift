import Foundation

/// Normalizes macOS NFD paths to NFC for reliable pasting into terminals, prompts, and agent contexts.
public enum PathCopyFormatter {
    public static func nfcNormalize(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping
    }

    public static func agentPathsText(for urls: [URL]) -> String {
        urls.map { nfcNormalize(DirectoryHistory.normalize($0.path)) }.joined(separator: "\n")
    }
}
