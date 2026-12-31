import Testing
@testable import NeuralEngine

@Test func rejectChangedInitialParameters() throws {
    let data = try points()
    var trainer = try makeTrainer(.binaryPoints, data, epochs: 2)
    let initial = trainer.trainingSnapshot()
    _ = try trainer.advance()
    let changed = TrainingSnapshot(version: 1, config: initial.config, model: trainer.modelSnapshot(),
        optimizer: initial.optimizer, cursor: initial.cursor, dataset: initial.dataset,
        partitions: initial.partitions, permutation: initial.permutation, random: initial.random, history: [])
    #expect(throws: EngineError.invalidSnapshot("initialState")) {
        try Trainer(restoring: changed, dataset: data)
    }
}

@Test func rejectWrongClassCounts() throws {
    let data = try points()
    var t = try makeTrainer(.binaryPoints, data, epochs: 1)
    try finish(&t)
    let s = t.trainingSnapshot()
    let row = s.history[0]
    let wrong = SplitMetrics(count: 12, dataLoss: 1, taskMetrics:
        .classification(accuracy: 1, confusion: [[12,0],[0,0]]))
    let history = [TrainingMetrics(epoch: 1, step: row.step, training: row.training,
        validation: wrong, regularizationLoss: row.regularizationLoss)]
    let changed = TrainingSnapshot(version: 1, config: s.config, model: s.model, optimizer: s.optimizer,
        cursor: s.cursor, dataset: s.dataset, partitions: s.partitions, permutation: s.permutation,
        random: s.random, history: history)
    #expect(throws: EngineError.invalidSnapshot("classFrequency")) {
        try Trainer(restoring: changed, dataset: data)
    }
}
