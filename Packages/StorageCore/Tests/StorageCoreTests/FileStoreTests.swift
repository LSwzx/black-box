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
