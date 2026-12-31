import Foundation
import Testing
import NeuralEngine
import StorageCore
@testable import ExperimentCore

func tempFolder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
}

@Test func recordAndStateRoundTrip() throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let repo = try Repository(store: FileStore(root: root))
    let config = try ExperimentConfig.demo()
    var entry = try repo.initial(config, name: "  Demo  ")
    try repo.save(&entry)
    let loaded = try repo.load(entry.record.id)
    #expect(loaded.record.name == "Demo")
    #expect(loaded.record == entry.record)
    #expect(loaded.snapshot == entry.snapshot)
    #expect(loaded.record.classCounts == [28,28])
    let bytes = try repo.store.load(entry.record.id)
    #expect(bytes.snapshot.starts(with: "bplist00".utf8))
    #expect(throws: ExperimentError.invalidName) { try repo.initial(config, name: "  ") }
}

@Test func maxSeed() throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let repo = try Repository(store: FileStore(root: root))
    let spec = try ExperimentConfig.demo(.sine).training
    let training = try TrainingConfig(network: spec.network, optimizer: spec.optimizer,
                                      batchSize: 16, epochs: 2, seed: UInt64.max)
    var entry = try repo.initial(ExperimentConfig(dataset: .sine, training: training), name: "Seed")
    try repo.save(&entry)
    #expect(try repo.load(entry.record.id).snapshot.config.seed == UInt64.max)
}
