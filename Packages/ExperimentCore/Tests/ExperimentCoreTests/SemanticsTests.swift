import Foundation
import Testing
import NeuralEngine
import StorageCore
@testable import ExperimentCore

@Test func countsMustMatchTrainingPartition() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let store = try FileStore(root: root)
    let id = try await m.importCompletedDemo()
    let before = try await m.detail(id)
    #expect(before.summary.classCounts == [34,38])
    try rewrite(store, id) { row, _ in row["classCounts"] = [1,71] }
    await #expect(throws: ExperimentError.inconsistentRecord) { try await m.detail(id) }
    let ready = try await m.create(name: "Empty", config: .demo())
    try rewrite(store, ready, foreign: true) { row, _ in row["classCounts"] = [1,55] }
    await #expect(throws: ExperimentError.inconsistentRecord) { try await m.detail(ready) }
}

@Test func foreignPauseRequiresNewIdentity() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let store = try FileStore(root: root)
    let id = try await m.create(name: "Pause", config: .demo())
    try await m.start(id)
    while try await m.detail(id).cursor.step == 0 { await Task.yield() }
    try await m.pause(id)
    let local = try await m.detail(id)
    #expect(local.continuation == .resumeExactly)
    try rewrite(store, id, foreign: true) { _,_ in }
    let foreign = try await m.detail(id)
    #expect(foreign.continuation == .restartOnly)
    await #expect(throws: ExperimentError.incompatibleEnvironment) { try await m.resume(id) }
    let newID = try await m.restartFromConfig(id, name: "Fresh")
    let fresh = try await m.detail(newID)
    #expect(newID != id && fresh.sourceID == id && fresh.config == foreign.config)
    #expect(fresh.status == .ready && fresh.cursor.step == 0 && fresh.history.isEmpty)
    #expect(fresh.continuation == .unavailable)
    await #expect(throws: ExperimentError.invalidTransition) { try await m.resume(newID) }
    try await m.start(newID)
    let done = try await m.wait(newID)
    #expect(done.status == .completed)
    let unchanged = try await m.detail(id)
    #expect(unchanged == foreign)
}

@Test func fixedTestSetHasNoFraction() throws {
    let config = try ExperimentConfig.demo(.mnist).training
    #expect(config.split.test == nil)
    for rate: Float in [0.10, 0.15, 0.50] {
        #expect(throws: EngineError.invalid("fixedTestSet")) {
            try TrainingConfig(network: config.network, optimizer: config.optimizer,
                batchSize: 32, epochs: 1, seed: 42, split: SplitPolicy(test: rate))
        }
    }
    let bytes = try JSONEncoder().encode(config)
    var legacy = try #require(JSONSerialization.jsonObject(with: bytes) as? Object)
    legacy["split"] = ["validation": 0.15, "test": 0.15]
    let migrated = try JSONDecoder().decode(TrainingConfig.self,
        from: JSONSerialization.data(withJSONObject: legacy))
    #expect(migrated == config)
    let trainer = try Trainer(config: migrated, dataset: BuiltIn.mnist.load())
    #expect(trainer.partitions.test == Array(400..<500))
}

@Test func optimizerAndRateAreIndependent() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = try ExperimentManager(root: root)
    let spec = try ExperimentConfig.demo().training.network
    func run(_ optimizer: OptimizerConfig) async throws -> UUID {
        let t = try TrainingConfig(network: spec, optimizer: optimizer, batchSize: 8, epochs: 5, seed: 42)
        let id = try await manager.create(name: "Run", config: ExperimentConfig(dataset: .points, training: t))
        try await manager.start(id)
        _ = try await manager.wait(id)
        return id
    }
    let base = try await run(.adam(learningRate: 0.01))
    let rate = try await run(.adam(learningRate: 0.02))
    let beta = try await run(.adam(learningRate: 0.01, beta1: 0.8))
    let type = try await run(.sgd(learningRate: 0.01))
    let rateDiff = try await manager.compare(base, rate)
    let betaDiff = try await manager.compare(base, beta)
    let typeDiff = try await manager.compare(base, type)
    #expect(rateDiff.differences == [.learningRate])
    #expect(betaDiff.differences == [.optimizerParameters])
    #expect(typeDiff.differences == [.optimizer])
}

@Test func foreignDraftRestartsExplicitlyWithoutChangingSource() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let store = try FileStore(root: root)
    for field in ["system", "mode"] {
        let id = try await m.create(name: "Draft", config: .demo())
        let local = try await m.detail(id)
        #expect(local.canStart && local.continuation == .unavailable)
        await #expect(throws: ExperimentError.invalidTransition) {
            try await m.restartFromConfig(id, name: "Unnecessary")
        }
        try rewrite(store, id) { row, _ in
            var env = try #require(row["environment"] as? Object)
            env[field] = field == "system" ? "other" : (local.environment.mode == "debug" ? "release" : "debug")
            row["environment"] = env
        }
        let original = try store.load(id)
        let foreign = try await m.detail(id)
        #expect(foreign.status == .ready && !foreign.canStart && foreign.continuation == .restartOnly)
        await #expect(throws: ExperimentError.incompatibleEnvironment) { try await m.start(id) }
        await #expect(throws: ExperimentError.incompatibleEnvironment) { try await m.events(for: id) }
        await #expect(throws: ExperimentError.incompatibleEnvironment) { try await m.update(id, config: local.config) }
        let freshID = try await m.restartFromConfig(id, name: "Local")
        let fresh = try await m.detail(freshID)
        #expect(freshID != id && fresh.sourceID == id && fresh.config == local.config)
        #expect(fresh.canStart && fresh.cursor.step == 0 && fresh.history.isEmpty)
        try await m.start(freshID)
        let done = try await m.wait(freshID)
        #expect(done.status == .completed)
        #expect(try store.load(id) == original)
    }
}
