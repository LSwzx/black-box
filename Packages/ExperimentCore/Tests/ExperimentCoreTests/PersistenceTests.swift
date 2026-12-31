import Foundation
import Testing
import NeuralEngine
import StorageCore
@testable import ExperimentCore

@Test func damagedItemIsolated() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = try ExperimentManager(root: root)
    let id = try await manager.create(name: "Original", config: .demo())
    let other = try await manager.create(name: "Other", config: .demo(.sine))
    try await manager.rename(id, to: "New")
    try Data([1]).write(to: root.appendingPathComponent(id.uuidString + "/2/state.bin"))
    let items = try await manager.inventory()
    #expect(throws: StorageError.corrupt) { try items[id]?.get() }
    #expect(try items[other]?.get().name == "Other")
    let restored = try await manager.recoverPrevious(id, name: "Recovered")
    let record = try await manager.detail(restored)
    #expect(record.sourceID == id && record.status == .ready)
}

@Test func failedSavePropagates() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    try FileManager.default.removeItem(at: root)
    try Data([1]).write(to: root)
    await #expect(throws: StorageError.self) { try await m.create(name: "Blocked", config: .demo()) }
}

@Test func numericalFailureIsPersisted() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let net = try ExperimentConfig.demo(.sine).training.network
    let training = try TrainingConfig(network: net, optimizer: .sgd(learningRate: .greatestFiniteMagnitude),
                                      batchSize: 1, epochs: 3, seed: 42)
    let id = try await m.create(name: "Failure", config: ExperimentConfig(dataset: .sine, training: training))
    try await m.start(id)
    await #expect(throws: EngineError.self) { try await m.wait(id) }
    let reopened = try ExperimentManager(root: root)
    let record = try await reopened.detail(id)
    #expect(record.status == .failed && record.history.isEmpty)
}
