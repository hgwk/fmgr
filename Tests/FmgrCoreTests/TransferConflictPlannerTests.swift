import Foundation
import Testing
@testable import FmgrCore

struct TransferConflictPlannerTests {
    private let destination = URL(fileURLWithPath: "/fake/dst", isDirectory: true)

    private func incoming(_ names: String...) -> [URL] {
        names.map { URL(fileURLWithPath: "/fake/src/\($0)") }
    }

    private func plan(
        _ incoming: [URL],
        existing: [String],
        isCaseSensitive: Bool = false,
        directories: Set<String> = []
    ) -> TransferConflictPlan {
        TransferConflictPlanner.plan(
            incoming: incoming,
            destination: destination,
            existingNames: existing,
            isCaseSensitive: isCaseSensitive,
            isDirectory: { directories.contains($0.path) }
        )
    }

    @Test func differentNamesDoNotConflict() {
        let result = plan(incoming("a.txt", "b.txt"), existing: ["c.txt"])
        #expect(!result.hasConflicts)
        #expect(!result.containsDirectoryConflict)
    }

    @Test func sameNameConflictsAndPointsAtExistingFile() {
        let sources = incoming("a.txt", "b.txt")
        let result = plan(sources, existing: ["b.txt"])
        #expect(result.conflicts == [
            TransferConflict(source: sources[1], existing: destination.appendingPathComponent("b.txt")),
        ])
        #expect(result.existingCount == 1)
        #expect(!result.containsDirectoryConflict)
    }

    @Test func composedAndDecomposedNamesConflict() {
        let composed = "한글é.txt".precomposedStringWithCanonicalMapping
        let decomposed = "한글é.txt".decomposedStringWithCanonicalMapping
        #expect(plan(incoming(composed), existing: [decomposed]).existingCount == 1)
        #expect(plan(incoming(decomposed), existing: [composed]).existingCount == 1)
    }

    @Test func letterCaseConflictsOnlyOnCaseInsensitiveVolumes() {
        let sources = incoming("report.txt")
        #expect(plan(sources, existing: ["Report.TXT"]).existingCount == 1)
        #expect(!plan(sources, existing: ["Report.TXT"], isCaseSensitive: true).hasConflicts)
    }

    @Test func folderOnEitherSideSetsDirectoryFlag() {
        let sources = incoming("item", "plain.txt")
        let names = ["item", "plain.txt"]
        #expect(plan(sources, existing: names, directories: ["/fake/dst/item"]).containsDirectoryConflict)
        #expect(plan(sources, existing: names, directories: ["/fake/src/item"]).containsDirectoryConflict)
        #expect(!plan(sources, existing: names, directories: ["/fake/dst/unrelated"]).containsDirectoryConflict)
    }

    @Test func mergeIsOfferedOnlyWhenEveryFolderConflictIsMergeable() {
        func canMerge(_ directories: Set<String>, mergeable: Set<String>) -> Bool {
            TransferConflictPlanner.plan(
                incoming: incoming("one", "two", "plain.txt"),
                destination: destination,
                existingNames: ["one", "two", "plain.txt"],
                isDirectory: { directories.contains($0.path) },
                isMergeable: { source, _ in mergeable.contains(source.lastPathComponent) }
            ).canMerge
        }
        #expect(canMerge(["/fake/src/one", "/fake/dst/one"], mergeable: ["one"]))
        #expect(!canMerge(["/fake/src/one", "/fake/dst/two"], mergeable: ["one"]))
        #expect(!canMerge([], mergeable: ["one"]))
    }

    @Test func duplicateIncomingNamesConflictWithoutAnExistingFile() {
        let first = URL(fileURLWithPath: "/fake/one/a.txt")
        let second = URL(fileURLWithPath: "/fake/two/A.txt")
        let result = plan([first, second], existing: [])
        #expect(result.conflicts == [TransferConflict(source: second, existing: nil)])
        #expect(result.existingCount == 0)
    }

    @Test func sameFolderCopyNeverConflicts() {
        let source = destination.appendingPathComponent("a.txt")
        #expect(!plan([source], existing: ["a.txt"]).hasConflicts)
    }

    @Test func aliasedPathToSameFolderNeverConflicts() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-conflict-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let real = root.appendingPathComponent("real", isDirectory: true)
        let alias = root.appendingPathComponent("alias")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: real)
        let file = real.appendingPathComponent("a.txt")
        try Data("a".utf8).write(to: file)

        #expect(!TransferConflictPlanner.plan(incoming: [file], destination: alias).hasConflicts)
        let outside = root.appendingPathComponent("a.txt")
        #expect(TransferConflictPlanner.plan(incoming: [outside], destination: alias).existingCount == 1)
    }
}
