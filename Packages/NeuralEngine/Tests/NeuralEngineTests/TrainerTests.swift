import Testing
@testable import NeuralEngine

func makeTrainer(_ task: LearningTask, _ data: Dataset, epochs: Int, batch: Int = 8,
                 seed: UInt64 = 42, opt: OptimizerConfig = .adam(learningRate: 0.01)) throws -> Trainer {
    let spec = try config(task, [.tanh], width: 16)
    return try Trainer(config: TrainingConfig(network: spec, optimizer: opt, batchSize: batch,
                                               epochs: epochs, seed: seed), dataset: data)
}
func finish(_ trainer: inout Trainer) throws {
    while trainer.cursor.phase != .completed { _ = try trainer.advance() }
}

@Test func binaryTraining() throws {
    var t = try makeTrainer(.binaryPoints, points(), epochs: 50)
    let initial = try t.evaluate(t.partitions.validation)
    try finish(&t)
    let r = try #require(t.history.last)
    guard case .classification(let accuracy, _) = r.validation.taskMetrics else { Issue.record("task"); return }
    print("metrics=points initial=\(initial.dataLoss) final=\(r.validation.dataLoss) accuracy=\(accuracy)")
    #expect(accuracy >= 0.95 && r.validation.dataLoss < initial.dataLoss)
    #expect(t.history.count == 50 && t.cursor.step == 350)
    #expect(try t.evaluateTest().count == 12)
    #expect(throws: EngineError.self) { try t.advance() }
}

@Test func sineTraining() throws {
    var t = try makeTrainer(.sine, sineData(), epochs: 200)
    let initial = try t.evaluate(t.partitions.validation)
    try finish(&t)
    let r = try #require(t.history.last)
    guard case .regression(let mae) = r.validation.taskMetrics,
          case .regression(let start) = initial.taskMetrics else { Issue.record("task"); return }
    print("metrics=sine initial=\(initial.dataLoss) final=\(r.validation.dataLoss) mae=\(mae)")
    #expect(r.validation.dataLoss < 0.05 && mae < start)
    #expect(t.history.count == 200)
}

@Test func controlsAndTail() throws {
    var t = try makeTrainer(.sine, sineData(13), epochs: 2, batch: 4, opt: .sgd(learningRate: 0.01))
    #expect(throws: EngineError.self) { try t.evaluateTest() }
    _ = try t.advance()
    let cursor = t.cursor
    try t.pause()
    try t.pause()
    #expect(throws: EngineError.self) { try t.advance() }
    #expect(t.cursor == cursor)
    try t.resume()
    var offsets: [Int] = []
    while t.cursor.phase == .training {
        _ = try t.advance()
        offsets.append(t.cursor.nextOffset)
    }
    #expect(offsets == [8,11])
    let p = t.network.parameters
    let state = t.random
    _ = try t.advance()
    #expect(t.network.parameters == p && t.random == state)
    try t.cancel()
    #expect(throws: EngineError.self) { try t.resume() }
    #expect(throws: EngineError.self) { try t.advance() }
    #expect(t.history.isEmpty)
}

@Test func identicalSeeds() throws {
    var a = try makeTrainer(.binaryPoints, points(), epochs: 3)
    var b = try makeTrainer(.binaryPoints, points(), epochs: 3)
    let c = try makeTrainer(.binaryPoints, points(), epochs: 3, seed: 17)
    #expect(a.permutation != c.permutation)
    #expect(a.network.parameters != c.network.parameters)
    while a.cursor.phase != .completed {
        #expect(a.permutation == b.permutation)
        _ = try a.advance()
        _ = try b.advance()
    }
    #expect(a.history == b.history)
    #expect(a.network.parameters == b.network.parameters)
    #expect(a.optimizer.state == b.optimizer.state)
}
