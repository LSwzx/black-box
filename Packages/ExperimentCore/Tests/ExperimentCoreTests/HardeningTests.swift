import Foundation
import Testing
import NeuralEngine
import StorageCore
@testable import ExperimentCore

// 通过存储接口发布编码合法、内容矛盾的记录，区分语义校验与文件校验。
typealias Object = [String: Any]

@discardableResult
func rewrite(_ store: FileStore, _ id: UUID, foreign: Bool = false,
             change: (inout Object, inout Object) throws -> Void) throws -> Int {
    let files = try store.load(id)
    var row = try #require(JSONSerialization.jsonObject(with: files.metadata) as? Object)
    var state = try #require(PropertyListSerialization.propertyList(
        from: files.snapshot, format: nil) as? Object)
    if foreign {
        var env = try #require(row["environment"] as? Object)
        env["system"] = "other"
        row["environment"] = env
    }
    try change(&row, &state)
    return try store.save(id, metadata: JSONSerialization.data(withJSONObject: row),
        snapshot: PropertyListSerialization.data(fromPropertyList: state, format: .binary, options: 0),
        expectedRevision: files.revision)
}

@Test func damagedRevisionRequiresConsent() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = try ExperimentManager(root: root)
    let id = try await manager.create(name: "Damaged", config: .demo())
    try await manager.rename(id, to: "New")
    let path = root.appendingPathComponent(id.uuidString + "/2/state.bin")
    try Data([0]).write(to: path)
    let copy = try await manager.recoverPrevious(id, name: "Recovered")
    let rows = try await manager.list()
    #expect(rows.count == 2)
    let bad = try #require(rows.first { $0.id == id })
    #expect(bad.revision == 2 && bad.issue == .damaged)
    await #expect(throws: ExperimentError.confirmationRequired) {
        try await manager.quarantineDamaged(id, expectedRevision: 2, confirmed: false)
    }
    await #expect(throws: StorageError.conflict) {
        try await manager.quarantineDamaged(id, expectedRevision: 1, confirmed: true)
    }
    await #expect(throws: ExperimentError.notDamaged) {
        try await manager.quarantineDamaged(copy, expectedRevision: 1, confirmed: true)
    }
    try await manager.quarantineDamaged(id, expectedRevision: 2, confirmed: true)
    let remaining = try await manager.list()
    #expect(remaining.map(\.id) == [copy])
    let dirs = try FileManager.default.contentsOfDirectory(atPath: root.path)
    let quarantine = try #require(dirs.first { $0.hasPrefix(".quarantine-") })
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(quarantine + "/1/state.bin").path))
    try await manager.start(copy)
    await #expect(throws: ExperimentError.busy) {
        try await manager.quarantineDamaged(copy, expectedRevision: 2, confirmed: true)
    }
    try await manager.cancel(copy)
}

@Test func uuidFileAndSingleDamagedGeneration() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = try ExperimentManager(root: root)
    let id = try await manager.create(name: "Broken", config: .demo())
    let ok = try await manager.create(name: "Good", config: .demo())
    let stray = UUID()
    try Data([0]).write(to: root.appendingPathComponent(stray.uuidString))
    try FileManager.default.removeItem(at: root.appendingPathComponent(id.uuidString + "/1/state.bin"))
    let inventory = try await manager.inventory()
    #expect(try inventory[ok]?.get().name == "Good")
    #expect(throws: StorageError.invalidRoot) { try inventory[stray]?.get() }
    let entries = try await manager.list()
    #expect(entries.first { $0.id == stray }?.issue == .notDirectory)
    #expect(entries.first { $0.id == id }?.issue == .damaged)
    try await manager.quarantineDamaged(id, expectedRevision: 1, confirmed: true)
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(stray.uuidString).path))
}

@Test func unknownModelCannotDisplaceBackup() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let store = try FileStore(root: root)
    let id = try await m.importCompletedDemo()
    let original = try store.load(id)
    let good = try await m.create(name: "Other", config: .demo())
    try rewrite(store, id, foreign: true) { _, snapshot in
        var model = try #require(snapshot["model"] as? Object)
        model["version"] = 999
        snapshot["model"] = model
    }
    await #expect(throws: ExperimentError.unsupportedVersion) { try await m.rename(id, to: "Bad") }
    await #expect(throws: ExperimentError.unsupportedVersion) { try await m.importCompletedDemo() }
    await #expect(throws: ExperimentError.unsupportedVersion) { try await m.compare(id, good) }
    await #expect(throws: ExperimentError.unsupportedVersion) { try await m.savedSnapshot(id) }
    await #expect(throws: ExperimentError.unsupportedVersion) { try await m.detail(id) }
    let restricted = try await m.list()
    #expect(restricted.first { $0.id == id }?.issue == .unsupported)
    await #expect(throws: ExperimentError.unsupportedVersion) { try await m.delete(id) }
    await #expect(throws: ExperimentError.unsupportedVersion) {
        try await m.quarantineDamaged(id, expectedRevision: 2, confirmed: true)
    }
    #expect(try store.load(id, previous: true) == original)
    let sample = try JSONDecoder().decode(ExperimentRecord.self, from: original.metadata)
    if sample.environment == .current {
        let copy = try await m.recoverPrevious(id, name: "Valid")
        let restored = try await m.detail(copy)
        #expect(restored.status == .completed)
    } else {
        await #expect(throws: ExperimentError.incompatibleEnvironment) {
            try await m.recoverPrevious(id, name: "Foreign")
        }
    }
    #expect(try store.load(id, previous: true) == original)
    // 模拟另一个写入方已经发布新代，旧的未知版本不能被恢复为新实验。
    try store.save(id, metadata: original.metadata, snapshot: original.snapshot,
                   expectedRevision: original.revision + 1)
    await #expect(throws: ExperimentError.unsupportedVersion) {
        try await m.recoverPrevious(id, name: "Invalid")
    }
}

@Test func malformedForeignSnapshotsRejected() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let store = try FileStore(root: root)
    for field in ["parameters", "optimizer", "cursor", "dataset", "network", "history"] {
        let id = try await m.create(name: field, config: .demo())
        try rewrite(store, id, foreign: true) { row, state in
            var model = try #require(state["model"] as? Object)
            switch field {
            case "parameters":
                model["parameters"] = []
            case "optimizer":
                state["optimizer"] = ["sgd": Object()]
            case "cursor", "history":
                var cursor = try #require(state["cursor"] as? Object)
                cursor["epoch"] = field == "history" ? 2 : 0
                state["cursor"] = cursor
                row["cursor"] = cursor
            case "dataset":
                var config = try #require(row["config"] as? Object)
                config["dataset"] = "noisyPoints"
                row["config"] = config
            default:
                var network = try #require(model["network"] as? Object)
                network["hidden"] = []
                model["network"] = network
            }
            state["model"] = model
        }
        await #expect(throws: (any Error).self) { try await m.detail(id) }
        await #expect(throws: (any Error).self) { try await m.rename(id, to: "Invalid") }
        #expect(try store.load(id, previous: true).revision == 1)
    }
}

@Test func shuffleReplayProtectsBothGenerations() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = try ExperimentManager(root: root)
    let store = try FileStore(root: root)
    let id = try await manager.create(name: "Baseline", config: .demo())
    try await manager.start(id)
    _ = try await manager.wait(id)
    let good = try store.load(id)
    for foreign in [false, true] {
        for field in ["permutation", "shuffle", "initialization"] {
            let revision = try rewrite(store, id, foreign: foreign) { _, state in
                if field == "permutation" {
                    var order = try #require(state[field] as? [Int])
                    order.swapAt(0, 1)
                    state[field] = order
                } else {
                    var streams = try #require(state["random"] as? Object)
                    streams[field] = "0"
                    state["random"] = streams
                }
            }
            let fault = EngineError.invalidSnapshot("shuffle")
            await #expect(throws: fault) { try await manager.detail(id) }
            await #expect(throws: fault) { try await manager.rename(id, to: "Invalid") }
            await #expect(throws: fault) { try await manager.savedSnapshot(id) }
            #expect(try store.latestRevision(id) == revision)
            #expect(try store.load(id, previous: true).snapshot == good.snapshot)
            let copy = try await manager.recoverPrevious(id, name: "Recovered")
            let restored = try await manager.detail(copy)
            #expect(restored.status == .completed)
            try store.save(id, metadata: good.metadata, snapshot: good.snapshot, expectedRevision: revision)
        }
    }
}

@Test func unverifiableForeignPreprocessingCannotRotateBackup() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = try ExperimentManager(root: root)
    let store = try FileStore(root: root)
    let id = try await manager.create(name: "Original", config: .demo())
    let good = try store.load(id)
    let revision = try rewrite(store, id, foreign: true) { _, state in
        var model = try #require(state["model"] as? Object)
        var preprocessing = try #require(model["preprocessing"] as? Object)
        var mean = try #require(preprocessing["mean"] as? Object)
        mean["bits"] = [Float(12).bitPattern, Float(13).bitPattern]
        preprocessing["mean"] = mean
        model["preprocessing"] = preprocessing
        state["model"] = model
    }
    await #expect(throws: ExperimentError.incompatibleEnvironment) {
        try await manager.rename(id, to: "Blocked")
    }
    #expect(try store.latestRevision(id) == revision)
    #expect(try store.load(id, previous: true) == good)
}
