import Foundation
import Testing
@testable import NeuralEngine

private func verifyStats(_ stats: ValueStatistics, _ values: [Float]) {
    #expect(values.min() == stats.minimum && values.max() == stats.maximum)
    #expect(abs(stats.mean - values.reduce(0,+) / Float(values.count)) < 1e-5)
}

@Test func inspectActualLayers() throws {
    let data = try points()
    let spec = try config(.binaryPoints, [.tanh, .sigmoid], width: 8)
    var trainer = try Trainer(config: TrainingConfig(network: spec, optimizer: .adam(learningRate: 0.01),
        batchSize: 8, epochs: 4, seed: 37), dataset: data)
    try finish(&trainer)
    let before = trainer.trainingSnapshot()
    let model = before.model
    let ids = [65, 0, 34]
    let snapshots = try model.activations(in: data, sampleIDs: ids)
    #expect(snapshots.map(\.sampleID) == ids)
    for (i, id) in ids.enumerated() {
        let raw = try data.batch([id][...], normalized: data.features).features
        let direct = try model.predict(raw)
        #expect(snapshots[i].rawOutput == Array(direct.values))
        let single = try model.activations(input: Array(raw.values))
        #expect(single.layers == snapshots[i].layers)
        #expect(single.layers.map { $0.neuronValues.count } == [8,8,1])
        var expected = try model.preprocessing.apply(raw)
        for (index, layer) in single.layers.enumerated() {
            expected = try trainer.network.layers[index].forward(expected).output
            #expect(layer.layerIndex == index && layer.neuronValues == Array(expected.values))
            verifyStats(layer.statistics, layer.neuronValues)
        }
    }
    for index in model.parameters.indices {
        let w = try model.weights(layer: index)
        let p = model.parameters[index]
        #expect(p.weight.shape == .matrix(rows: w.rows, columns: w.columns))
        #expect(w.biases == Array(p.bias.values))
        for r in 0..<w.rows {
            for c in 0..<w.columns {
                #expect(try p.weight.value(row: r, column: c) == w.weights[r*w.columns+c])
            }
        }
        verifyStats(w.statistics, w.weights)
        verifyStats(w.absoluteStatistics, w.weights.map(abs))
        #expect(w.absoluteCounts.reduce(0,+) == w.weights.count)
        for i in w.absoluteBinEdges.indices {
            let high = i + 1 < w.absoluteBinEdges.count ? w.absoluteBinEdges[i+1] : .infinity
            #expect(w.absoluteCounts[i] == w.weights.filter {
                abs($0) >= w.absoluteBinEdges[i] && abs($0) < high
            }.count)
        }
    }
    #expect(before == trainer.trainingSnapshot())
}

@Test func invalidVisualizationInputs() throws {
    let data = try points()
    let model = try makeTrainer(.binaryPoints, data, epochs: 1).modelSnapshot()
    for n in [Float.nan, .infinity, -.infinity] {
        #expect(throws: EngineError.nonFinite("tensor")) { try model.activations(input: [n,0]) }
    }
    for ids in [[], [-1], Array(0...32)] {
        #expect(throws: EngineError.self) { try model.activations(in: data, sampleIDs: ids) }
    }
    #expect(throws: EngineError.self) { try model.activations(input: [0]) }
    #expect(throws: EngineError.self) { try model.weights(layer: -1) }
    #expect(throws: EngineError.self) { try model.weights(layer: model.parameters.count) }
    let sine = try makeTrainer(.sine, sineData(), epochs: 1).modelSnapshot()
    #expect(throws: EngineError.invalid("boundaryTask")) { try sine.boundary(in: data) }
}

@Test func pointsGridMatchesRawPrediction() throws {
    let data = try points()
    var trainer = try makeTrainer(.binaryPoints, data, epochs: 10)
    try finish(&trainer)
    let saved = trainer.trainingSnapshot()
    let model = saved.model
    for res in [0,1,129,Int.max] {
        #expect(throws: EngineError.invalid("resolution")) { try model.boundary(in: data, resolution: res) }
    }
    let result = try model.boundary(in: data)
    #expect(result.resolution == 64 && result.grid.count == 4096)
    #expect(result.xRange == -1...1 && result.yRange == 0...1)
    #expect(result.samples.map(\.label) == data.ids.map { $0 / 40 })
    let large = try model.boundary(in: data, resolution: 128)
    #expect(large.grid.count == 16384)
    let small = try model.boundary(in: data, resolution: 17)
    for (i, point) in small.grid.enumerated() {
        #expect(point.x == -1 + Float(i % 17) / 8)
        #expect(point.y == Float(i / 17) / 16)
        let z = try model.predict(matrix(1,2,[point.x, point.y])).values[0]
        #expect(abs(point.probability - 1 / (1 + exp(-z))) < 1e-6)
        #expect(point.predictedClass == (z >= 0 ? 1 : 0))
    }
    #expect(trainer.trainingSnapshot() == saved)
}
