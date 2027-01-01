import Testing
@testable import FmgrCore

struct TransferProgressTests {
    @Test func textWithoutBytes() {
        let progress = TransferProgress(completed: 1, total: 5, currentName: "a.txt")
        #expect(progress.title(verb: "Copying") == "Copying…")
        #expect(progress.positionText == "2 of 5")
        #expect(progress.fraction == nil)
        #expect(progress.bytesText == nil)
        #expect(progress.statusText(verb: "Copying") == "Copying 2 of 5…")
    }

    @Test func mergeReplacesTheVerbAndBytesGiveAFraction() {
        let progress = TransferProgress(
            completed: 0, total: 1, currentName: "a.txt", copiedBytes: 250_000, totalBytes: 1_000_000, isMerging: true
        )
        #expect(progress.title(verb: "Moving") == "Merging…")
        #expect(progress.fraction == 0.25)
        #expect(progress.statusText(verb: "Moving") == "Merging 1 of 1 — 250 KB / 1 MB…")
    }

    @Test func unknownSizeHasNoFraction() {
        #expect(TransferProgress(completed: 0, total: 1, currentName: "a", copiedBytes: 0, totalBytes: 0).fraction == nil)
    }
}
