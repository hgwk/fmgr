import Foundation
import Testing
@testable import FmgrCore

struct FileDropValidatorTests {
    @Test func rejectsSelfAndDescendantDrops() {
        let folder = URL(fileURLWithPath: "/tmp/project")
        let child = URL(fileURLWithPath: "/tmp/project/src")
        let grandchild = URL(fileURLWithPath: "/tmp/project/src/core")
        let sibling = URL(fileURLWithPath: "/tmp/project-backup")

        #expect(FileDropValidator.validSources(from: [folder], into: folder, action: .move).isEmpty)
        #expect(FileDropValidator.validSources(from: [folder], into: child, action: .move).isEmpty)
        #expect(FileDropValidator.validSources(from: [folder], into: grandchild, action: .copy).isEmpty)
        // Sibling with shared prefix must still be allowed.
        #expect(FileDropValidator.validSources(from: [folder], into: sibling, action: .move).count == 1)
    }

    @Test func rejectsSameParentMoveButAllowsSameParentCopy() {
        let dir = URL(fileURLWithPath: "/tmp/docs")
        let file = URL(fileURLWithPath: "/tmp/docs/readme.md")

        #expect(FileDropValidator.validSources(from: [file], into: dir, action: .move).isEmpty)
        #expect(FileDropValidator.validSources(from: [file], into: dir, action: .copy).count == 1)
    }

    @Test func deduplicatesAndResolvesCopyVsMove() {
        let a = URL(fileURLWithPath: "/tmp/a/file.txt")
        let aDup = URL(fileURLWithPath: "/tmp/a/./file.txt")
        let dest = URL(fileURLWithPath: "/tmp/b")

        #expect(FileDropValidator.validSources(from: [a, aDup], into: dest, action: .move).count == 1)
        #expect(FileDropValidator.resolveAction(sourceAllowsMove: false, optionKeyHeld: false, sources: [a], destination: dest) == .copy)
        #expect(FileDropValidator.resolveAction(sourceAllowsMove: true, optionKeyHeld: true, sources: [a], destination: dest) == .copy)
        #expect(FileDropValidator.resolveAction(sourceAllowsMove: true, optionKeyHeld: false, sources: [a], destination: dest) == .move)
    }
}
