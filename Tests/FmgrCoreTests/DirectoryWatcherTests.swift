import Foundation
import Testing
@testable import FmgrCore

@Suite("DirectoryWatcher", .serialized)
@MainActor
struct DirectoryWatcherTests {
    private final class Counter {
        var value = 0
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-watcher-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func write(_ name: String, in dir: URL) throws {
        try Data("x".utf8).write(to: dir.appendingPathComponent(name))
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(500))
    }

    private func waitUntil(_ condition: () -> Bool) async throws -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    @Test("a burst of changes is reported and coalesced by the debounce")
    func notifiesAndCoalesces() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let counter = Counter()
        let watcher = DirectoryWatcher { counter.value += 1 }
        watcher.watch(path: dir.path)

        for i in 0..<10 { try write("f\(i).txt", in: dir) }
        #expect(try await waitUntil { counter.value > 0 })
        try await settle()
        #expect(counter.value <= 2)
        watcher.stop()
    }

    private func append(to name: String, in dir: URL) throws {
        let handle = try FileHandle(forWritingTo: dir.appendingPathComponent(name))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("more".utf8))
        try handle.close()
    }

    @Test("a burst that never pauses is still reported while it runs")
    func maxWaitDuringBurst() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let clock = ContinuousClock(), start = clock.now
        var reports: [Duration] = [], writes = 0
        let watcher = DirectoryWatcher { reports.append(clock.now - start) }
        watcher.watch(path: dir.path)

        while clock.now - start < .milliseconds(1_600) {
            try write("f\(writes).txt", in: dir)
            writes += 1
            try await Task.sleep(for: .milliseconds(30))
        }
        watcher.stop()
        #expect(reports.count >= 2 && reports.count <= 5)
        #expect(try #require(reports.first) < .milliseconds(900))
    }

    @Test("writes and tag changes inside direct children are reported, deeper ones are not")
    func directChildChanges() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let sub = dir.appendingPathComponent("하위", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try write("문서.txt", in: dir)
        try write("nested.txt", in: sub)
        // Let the events of the setup pass before the stream starts.
        try await settle()
        let counter = Counter()
        let watcher = DirectoryWatcher { counter.value += 1 }
        watcher.watch(path: dir.path)
        try await settle()
        counter.value = 0

        try append(to: "nested.txt", in: sub)
        try write("nested2.txt", in: sub)
        try await settle()
        #expect(counter.value == 0)

        try append(to: "문서.txt", in: dir)
        #expect(try await waitUntil { counter.value > 0 })
        try await settle()
        counter.value = 0
        try FinderTags.write([FinderTag(name: "Red", color: .red)], path: dir.appendingPathComponent("문서.txt").path)
        #expect(try await waitUntil { counter.value > 0 })

        watcher.stop()
        try await settle()
        counter.value = 0
        try append(to: "문서.txt", in: dir)
        try await settle()
        #expect(counter.value == 0)
    }

    @Test("stop silences pending and later changes")
    func stopSilences() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let counter = Counter()
        let watcher = DirectoryWatcher { counter.value += 1 }
        watcher.watch(path: dir.path)

        try write("before.txt", in: dir)
        watcher.stop()
        try write("after.txt", in: dir)
        try await settle()
        #expect(counter.value == 0)
    }

    @Test("a folder deleted and recreated at the same path stays watched")
    func rearmsAfterRecreate() async throws {
        let fm = FileManager.default
        let dir = try makeTempDir()
        defer { try? fm.removeItem(at: dir) }
        let counter = Counter()
        let watcher = DirectoryWatcher { counter.value += 1 }
        watcher.watch(path: dir.path)

        try fm.removeItem(at: dir)
        #expect(try await waitUntil { counter.value > 0 })
        let afterDelete = counter.value
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        // Re-arming itself notifies, so wait for that before checking a later change.
        #expect(try await waitUntil { counter.value > afterDelete })
        try await settle()

        let afterRearm = counter.value
        try write("new.txt", in: dir)
        #expect(try await waitUntil { counter.value > afterRearm })
        watcher.stop()
    }
}
