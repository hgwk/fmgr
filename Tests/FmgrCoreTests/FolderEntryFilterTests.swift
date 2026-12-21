import Foundation
import Testing
@testable import FmgrCore

struct FolderEntryFilterTests {
    private func entry(_ name: String, isDir: Bool = false) -> FileEntry {
        FileEntry(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name, isDirectory: isDir)
    }

    @Test func emptyQueryPreservesInputOrder() {
        let input = [entry("zeta.txt"), entry("alpha.txt"), entry("beta.txt")]
        #expect(FolderEntryFilter.filter(input, query: "").map(\.name) == ["zeta.txt", "alpha.txt", "beta.txt"])
        #expect(FolderEntryFilter.filter(input, query: "   ").map(\.name) == ["zeta.txt", "alpha.txt", "beta.txt"])
    }

    @Test func ranksPrefixBeforeSubstringBeforeFuzzy() {
        let input = [
            entry("r_e_p_o_r_t.md"),
            entry("annual-report.pdf"),
            entry("Report-2026.pdf"),
            entry("unrelated.txt"),
        ]
        let filtered = FolderEntryFilter.filter(input, query: "report")
        #expect(filtered.map(\.name) == ["Report-2026.pdf", "annual-report.pdf", "r_e_p_o_r_t.md"])
    }

    @Test func matchesCaseAndDiacriticInsensitively() {
        let input = [entry("Café-Menu.pdf"), entry("resume.docx")]
        let filtered = FolderEntryFilter.filter(input, query: "cafe")
        #expect(filtered.map(\.name) == ["Café-Menu.pdf"])
        #expect(FolderEntryFilter.filter(input, query: "zzzz").isEmpty)
    }
}
