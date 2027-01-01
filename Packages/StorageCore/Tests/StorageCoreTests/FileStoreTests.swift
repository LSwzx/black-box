import Foundation
import Testing
import StorageCore

private let json = Data("{\"name\":\"demo\"}".utf8)
private let bytes = Data([0,1,2,255])
private func temporary(_ body: (FileStore, URL, UUID) throws -> Void) throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("本地-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try body(FileStore(root: url), url, UUID())
}

@Test func roundTripAndRevision() throws {
    try temporary { store, url, id in
        #expect(throws: StorageError.missing) { try store.load(id) }
        #expect(try store.save(id, metadata: json, snapshot: bytes, expectedRevision: 0) == 1)
        let reopened = try FileStore(root: url)
        #expect(try reopened.list() == [id])
        #expect(try reopened.load(id).metadata == json)
        #expect(try reopened.load(id).snapshot == bytes)
        #expect(try reopened.save(id, metadata: json, snapshot: bytes, expectedRevision: 1) == 1)
        #expect(throws: StorageError.conflict) { try store.save(id, metadata: json, snapshot: bytes, expectedRevision: 0) }
        try reopened.delete(id, expectedRevision: 1)
        #expect(try store.list().isEmpty)
    }
}

@Test func corruptionAndRecovery() throws {
    try temporary { store, url, id in
        try store.save(id, metadata: json, snapshot: bytes, expectedRevision: 0)
        try store.save(id, metadata: json, snapshot: Data([1]), expectedRevision: 1)
        let dir = url.appendingPathComponent(id.uuidString + "/2")
        try Data([2]).write(to: dir.appendingPathComponent("state.bin"))
        #expect(throws: StorageError.corrupt) { try store.load(id) }
        #expect(try store.load(id, previous: true).snapshot == bytes)
        try FileManager.default.removeItem(at: dir.appendingPathComponent("state.bin"))
        #expect(throws: StorageError.corrupt) { try store.load(id) }
        try Data("{\"version\":99}".utf8).write(to: dir.appendingPathComponent("manifest.json"))
        #expect(throws: StorageError.unsupported(99)) { try store.load(id) }
        #expect(throws: StorageError.unsupported(99)) {
            try store.save(id, metadata: json, snapshot: bytes, expectedRevision: 2)
        }
    }
}

@Test func interruptedAndFailedWrites() throws {
    try temporary { store, url, id in
        try store.save(id, metadata: json, snapshot: bytes, expectedRevision: 0)
        let pending = url.appendingPathComponent(id.uuidString + "/.pending-interruption")
        try FileManager.default.createDirectory(at: pending, withIntermediateDirectories: true)
        try Data([1]).write(to: pending.appendingPathComponent("state.bin"))
        #expect(try store.load(id).snapshot == bytes)
        #expect(throws: StorageError.corrupt) { try store.save(id, metadata: json, snapshot: Data(), expectedRevision: 1) }
        let blocked = UUID()
        try bytes.write(to: url.appendingPathComponent(blocked.uuidString))
        #expect(throws: StorageError.self) { try store.save(blocked, metadata: json, snapshot: bytes, expectedRevision: 0) }
        #expect(try store.load(id).revision == 1)
    }
}

@Test func localOnly() throws {
    let remote = try #require(URL(string: "https://example.invalid"))
    #expect(throws: StorageError.invalidRoot) { try FileStore(root: remote) }
}

private func record(_ revision: Int) -> Data {
    Data("{\"revision\":\(revision)}".utf8)
}

private func snapshot(_ revision: Int) -> Data {
    Data(repeating: UInt8(revision), count: 1024)
}

@Test func concurrentReadsDuringPublication() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try FileStore(root: root)
    let other = UUID()
    let id = UUID()
    try store.save(other, metadata: json, snapshot: bytes, expectedRevision: 0)
    try store.save(id, metadata: record(1), snapshot: snapshot(1), expectedRevision: 0)

    // 每轮只允许看到发布前或发布后的完整一代，不能混合两代的文件。
    for next in 2...17 {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                let writer = try FileStore(root: root)
                let revision = try writer.save(id, metadata: record(next), snapshot: snapshot(next),
                                               expectedRevision: next - 1)
                #expect(revision == next)
            }
            for _ in 0..<4 {
                group.addTask {
                    let files = try store.load(id)
                    #expect(files.revision == next - 1 || files.revision == next)
                    #expect(files.metadata == record(files.revision))
                    #expect(files.snapshot == snapshot(files.revision))
                    let summary = try store.metadata(id)
                    #expect(summary.revision >= files.revision && summary.revision <= next)
                    #expect(summary.bytes == record(summary.revision))
                }
            }
            group.addTask {
                let files = try store.load(other)
                #expect(files.metadata == json && files.snapshot == bytes)
                #expect(try Set(store.list()) == [id, other])
            }
            try await group.waitForAll()
        }
        #expect(try store.load(id, previous: true).snapshot == snapshot(next - 1))
    }

    // 失败的写入不能轮换或破坏有效备份。
    let latest = try store.load(id)
    let prior = try store.load(id, previous: true)
    #expect(throws: StorageError.corrupt) {
        try store.save(id, metadata: Data(), snapshot: bytes, expectedRevision: latest.revision)
    }
    #expect(try store.load(id) == latest)
    #expect(try store.load(id, previous: true) == prior)
}

@Test func concurrentSaveAndDeleteRespectRevision() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try FileStore(root: root)
    let reopened = try FileStore(root: root)
    for _ in 0..<16 {
        let id = UUID()
        try store.save(id, metadata: json, snapshot: bytes, expectedRevision: 0)
        // 两个实例凭同一代号竞争，失败方只能收到版本冲突。
        async let saved: Bool = {
            do {
                try store.save(id, metadata: record(2), snapshot: snapshot(2), expectedRevision: 1)
                return true
            } catch StorageError.conflict { return false }
        }()
        async let deleted: Bool = {
            do {
                try reopened.delete(id, expectedRevision: 1)
                return true
            } catch StorageError.conflict { return false }
        }()
        let (didSave, didDelete) = try await (saved, deleted)
        #expect(didSave != didDelete)
        if didSave {
            let latest = try reopened.load(id)
            #expect(latest.revision == 2 && latest.metadata == record(2) && latest.snapshot == snapshot(2))
            #expect(try reopened.load(id, previous: true).snapshot == bytes)
        } else {
            #expect(throws: StorageError.missing) { try store.load(id) }
            #expect(try store.latestRevision(id) == nil)
        }
    }
}
