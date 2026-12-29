import CryptoKit
import Foundation

public struct FileRichMetadata: Equatable, Sendable {
    public let sha256Prefix: String?
    public let textLineCount: Int?
    public let markdownHeading: String?
    public let textSnippet: String?
    public let isOfficeLocked: Bool
    /// Branch only; change counts come from `GitRepoInspector.loadStatus` on request.
    public let gitSummary: String?
    public let pptxSlideCount: Int?
    public let pptxFirstTitle: String?
    public let xlsxSheetNames: [String]?
    public let zipSummary: ZipArchiveSummary?

    public init(
        sha256Prefix: String? = nil,
        textLineCount: Int? = nil,
        markdownHeading: String? = nil,
        textSnippet: String? = nil,
        isOfficeLocked: Bool = false,
        gitSummary: String? = nil,
        pptxSlideCount: Int? = nil,
        pptxFirstTitle: String? = nil,
        xlsxSheetNames: [String]? = nil,
        zipSummary: ZipArchiveSummary? = nil
    ) {
        self.sha256Prefix = sha256Prefix
        self.textLineCount = textLineCount
        self.markdownHeading = markdownHeading
        self.textSnippet = textSnippet
        self.isOfficeLocked = isOfficeLocked
        self.gitSummary = gitSummary
        self.pptxSlideCount = pptxSlideCount
        self.pptxFirstTitle = pptxFirstTitle
        self.xlsxSheetNames = xlsxSheetNames
        self.zipSummary = zipSummary
    }

    public var hasAnyValue: Bool {
        sha256Prefix != nil
            || textLineCount != nil
            || markdownHeading != nil
            || textSnippet != nil
            || isOfficeLocked
            || gitSummary != nil
            || pptxSlideCount != nil
            || pptxFirstTitle != nil
            || (xlsxSheetNames?.isEmpty == false)
            || zipSummary != nil
    }

    private static let maxHashBytes: Int64 = 64 * 1024 * 1024
    private static let maxTextInspectBytes: Int64 = 2 * 1024 * 1024
    private static let hashChunkSize = 64 * 1024
    private static let maxSnippetLines = 12
    private static let maxSnippetChars = 1_500

    private static let textExtensions: Set<String> = [
        "md", "markdown", "txt", "json", "swift", "py", "js", "ts", "tsx", "jsx",
        "css", "html", "xml", "yaml", "yml", "toml", "sh", "zsh", "csv", "tsv",
        "log", "ini", "cfg",
    ]
    private static let officeExtensions: Set<String> = ["docx", "xlsx", "pptx"]
    private static let markdownExtensions: Set<String> = ["md", "markdown"]

    /// Once `isCancelled` returns true, stops reading the file and leaves the content fields nil.
    public static func load(
        for url: URL,
        isDirectory: Bool = false,
        isCancelled: @Sendable () -> Bool = { false }
    ) -> FileRichMetadata {
        let resolved = url.resolvingSymlinksInPath()
        let gitSummary = GitRepoInspector.readBranchOnly(for: resolved)
        if isDirectory {
            return FileRichMetadata(gitSummary: gitSummary)
        }

        let locked = isOfficeLocked(for: resolved)
        let dataless = CloudItemStatus.isDataless(path: resolved.path)
        let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey])
        let cloudNotDownloaded = values?.ubiquitousItemDownloadingStatus == .notDownloaded
        guard !dataless, !cloudNotDownloaded, values?.isRegularFile == true else {
            return FileRichMetadata(isOfficeLocked: locked, gitSummary: gitSummary)
        }

        let fileSize = Int64(values?.fileSize ?? 0)
        let hashPrefix = fileSize <= maxHashBytes ? computeSHA256Prefix(for: resolved, isCancelled: isCancelled) : nil
        guard !isCancelled() else {
            return FileRichMetadata(isOfficeLocked: locked, gitSummary: gitSummary)
        }

        let ext = resolved.pathExtension.lowercased()
        var lineCount: Int?
        var heading: String?
        var snippet: String?
        if textExtensions.contains(ext), fileSize <= maxTextInspectBytes {
            if let textInfo = readTextPreview(for: resolved, isMarkdown: markdownExtensions.contains(ext)) {
                lineCount = textInfo.lineCount
                heading = textInfo.heading
                snippet = textInfo.snippet
            }
        }

        var pptxSlideCount: Int?
        var pptxFirstTitle: String?
        var xlsxSheetNames: [String]?
        var zipSummary: ZipArchiveSummary?
        if fileSize <= maxHashBytes {
            if ext == "xlsx" {
                xlsxSheetNames = OfficeXMLSummary.loadXLSXSheets(for: resolved)
            } else if ext == "pptx" {
                let pptx = OfficeXMLSummary.loadPPTXSummary(for: resolved)
                pptxSlideCount = pptx.slideCount
                pptxFirstTitle = pptx.firstTitle
            }
        }
        if ext == "zip" {
            zipSummary = ZipArchiveSummary.load(for: resolved)
        }

        return FileRichMetadata(
            sha256Prefix: hashPrefix,
            textLineCount: lineCount,
            markdownHeading: heading,
            textSnippet: snippet,
            isOfficeLocked: locked,
            gitSummary: gitSummary,
            pptxSlideCount: pptxSlideCount,
            pptxFirstTitle: pptxFirstTitle,
            xlsxSheetNames: xlsxSheetNames,
            zipSummary: zipSummary
        )
    }

    public static func isOfficeLocked(for url: URL, fileManager: FileManager = .default) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard officeExtensions.contains(ext) else { return false }
        let parent = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        if fileManager.fileExists(atPath: parent.appendingPathComponent("~$" + name).path) {
            return true
        }
        if name.count > 2 {
            let shortened = "~$" + String(name.dropFirst(2))
            if fileManager.fileExists(atPath: parent.appendingPathComponent(shortened).path) {
                return true
            }
        }
        return false
    }

    private static func computeSHA256Prefix(for url: URL, isCancelled: @Sendable () -> Bool) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            // A hash of only part of the file would look valid, so return nothing.
            guard !isCancelled() else { return nil }
            guard let chunk = try? handle.read(upToCount: hashChunkSize), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    private static func readTextPreview(for url: URL, isMarkdown: Bool) -> (lineCount: Int, heading: String?, snippet: String)? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        let allLines = text.split(separator: "\n", omittingEmptySubsequences: false)
        var lineCount = allLines.count
        if text.isEmpty { lineCount = 0 }
        else if text.hasSuffix("\n") { lineCount = max(0, lineCount - 1) }

        var heading: String?
        if isMarkdown {
            for line in allLines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("#") {
                    let afterHashes = trimmed.drop { $0 == "#" }
                    if afterHashes.first == " " {
                        heading = afterHashes.trimmingCharacters(in: .whitespaces)
                        break
                    }
                }
            }
        }

        let headLines = allLines.prefix(maxSnippetLines).map(String.init).joined(separator: "\n")
        let snippet = headLines.count > maxSnippetChars
            ? String(headLines.prefix(maxSnippetChars))
            : headLines
        return (lineCount, heading, snippet)
    }
}
