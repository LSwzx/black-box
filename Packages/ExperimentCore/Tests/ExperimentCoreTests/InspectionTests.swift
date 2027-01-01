import Foundation
import Testing
import NeuralEngine
import StorageCore
@testable import ExperimentCore

@Test func noisyBoundaryIsReadOnly() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = try ExperimentManager(root: root)
    let id = try await manager.importCompletedDemo()
    let store = try FileStore(root: root)
    let files = try store.load(id)
    let before = try await manager.savedSnapshot(id)
    let view = try await manager.inspect(id)
    let result = try view.boundary(resolution: 19)
    let data = try BuiltIn.noisyPoints.load()
    guard case .classes(let labels) = data.targets else { Issue.record("缺少分类标签"); return }
    let training = before.partitions.training
    #expect(result.grid.count == 361 && result.samples.count == 72)
    #expect(result.samples.map(\.id) == training && view.sampleIDs == training)
    for p in result.samples {
        let i = try #require(data.ids.firstIndex(of: p.id))
        #expect(p.label == labels[i])
        #expect(try data.features.value(row: i, column: 0) == p.x)
        #expect(try data.features.value(row: i, column: 1) == p.y)
    }
    #expect(result.grid.first?.x == result.samples.map(\.x).min())
    #expect(result.grid.last?.y == result.samples.map(\.y).max())
    for i in [0, 1, 18, 19, 255, 256, 360] {
        let point = result.grid[i]
        let tensor = try Tensor(shape: .matrix(rows: 1, columns: 2), values: [point.x, point.y])
        let z = try before.model.predict(tensor).value(row: 0, column: 0)
        #expect(point.predictedClass == (z >= 0 ? 1 : 0))
        #expect(abs(point.probability - 1 / (1 + exp(-z))) < 1e-5)
    }
    let layers = try view.activations(sampleIDs: Array(training.prefix(2)))
    #expect(layers[0].layers.map { $0.neuronValues.count } == [48,48,1])
    #expect(try view.weights(layer: 1).rows == 48)
    #expect(try store.load(id) == files)
    let after = try await manager.savedSnapshot(id)
    #expect(before == after)
}

@Test func liveInspectionUsesCommittedBatch() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let id = try await m.create(name: "Live", config: .demo())
    try await m.start(id)
    var view = try await m.inspect(id)
    while view.cursor.step == 0 {
        await Task.yield()
        view = try await m.inspect(id)
    }
    let fixed = try view.weights(layer: 0)
    _ = try view.activations(input: [0,1])
    let record = try await m.wait(id)
    #expect(try view.weights(layer: 0) == fixed)
    let copy = try await m.reproduce(id, name: "Control")
    let repeated = try await m.wait(copy)
    #expect(record.history == repeated.history)
}

private func checkTrainingView(_ view: ModelInspection, _ split: Partitions, _ data: Dataset) throws {
    let plot = try view.boundary(resolution: 5)
    let visible = plot.samples.map(\.id)
    #expect(visible == split.training && view.sampleIDs == split.training)
    #expect(Set(visible).isDisjoint(with: split.test + split.validation))
    let rows = try split.training.map { id in try #require(data.ids.firstIndex(of: id)) }
    let xs = try rows.map { try data.features.value(row: $0, column: 0) }
    let ys = try rows.map { try data.features.value(row: $0, column: 1) }
    #expect(plot.xRange.lowerBound == xs.min() && plot.xRange.upperBound == xs.max())
    #expect(plot.yRange.lowerBound == ys.min() && plot.yRange.upperBound == ys.max())
    guard case .classes(let labels) = data.targets else { Issue.record("缺少标签"); return }
    #expect(plot.samples.map(\.label) == rows.map { labels[$0] })
    #expect(plot.samples.map(\.x) == xs && plot.samples.map(\.y) == ys)
    for id in split.test + split.validation {
        #expect(throws: EngineError.invalid("sampleID")) {
            try view.activations(sampleIDs: [split.training[0], id])
        }
    }
    for point in plot.grid {
        let output = try view.activations(input: [point.x, point.y])
        let z = try #require(output.rawOutput.first)
        #expect(abs(point.probability - 1 / (1 + exp(-z))) < 1e-5)
    }
}

@Test func inspectionNeverIncludesHeldOutSamples() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    for dataset in [BuiltIn.points, .noisyPoints] {
        let data = try dataset.load()
        let spec = try ExperimentConfig.demo(dataset).training
        let options = try TrainingConfig(network: spec.network, optimizer: spec.optimizer,
                                         batchSize: 2, epochs: 3, seed: 123,
                                         split: SplitPolicy(validation: 0.2, test: 0.25))
        let config = try ExperimentConfig(dataset: dataset, training: options)
        let id = try await m.create(name: "Isolation", config: config)
        let saved = try await m.savedSnapshot(id)
        let split = saved.partitions
        try checkTrainingView(try await m.inspect(id), split, data)
        try await m.start(id)
        let live = try await m.inspect(id)
        try await m.pause(id)
        try checkTrainingView(live, split, data)
        try checkTrainingView(try await m.inspect(id), split, data)
        try await m.resume(id)
        _ = try await m.wait(id)
        let reopened = try ExperimentManager(root: root)
        try checkTrainingView(try await reopened.inspect(id), split, data)
        try checkTrainingView(try await reopened.inspect(id, savedEpoch: 2), split, data)
    }
}

@Test func activationPickerHidesReservedDigitsAndRegressionHoldouts() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    for source in [BuiltIn.mnist, .sine] {
        let id = try await m.create(name: "Samples", config: .demo(source))
        let saved = try await m.savedSnapshot(id)
        let view = try await m.inspect(id)
        let split = saved.partitions
        #expect(view.sampleIDs == split.training)
        let visible = try #require(split.training.first)
        let activation = try view.activations(sampleIDs: [visible])
        #expect(activation.first?.sampleID == visible)
        for hidden in split.test + split.validation {
            #expect(throws: EngineError.invalid("sampleID")) {
                try view.activations(sampleIDs: [hidden])
            }
        }
    }
}
