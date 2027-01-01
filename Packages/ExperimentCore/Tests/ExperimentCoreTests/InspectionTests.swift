import Foundation
import Testing
import NeuralEngine
import StorageCore
import ExperimentCore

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
    #expect(result.grid.count == 361 && result.samples.count == 100)
    #expect(result.samples.map(\.id) == view.sampleIDs && result.samples.map(\.label) == labels)
    for (i, p) in result.samples.enumerated() {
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
    let layers = try view.activations(sampleIDs: [3, 7])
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
