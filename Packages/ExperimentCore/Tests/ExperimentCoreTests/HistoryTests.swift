import Foundation
import Testing
import NeuralEngine
import ExperimentCore

@Test func emptyThenFullHistoryAndRetainedModels() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let id = try await m.create(name: "History", config: .demo())
    let empty = try await m.history(id)
    #expect(empty.all.isEmpty && empty.loss.isEmpty && empty.accuracy?.isEmpty == true)
    #expect(throws: ExperimentError.missingEpoch) { try empty.epoch(1) }
    let none = try await m.availableModelEpochs(id)
    #expect(none.isEmpty)
    try await m.start(id)
    let done = try await m.wait(id)
    let reopened = try ExperimentManager(root: root)
    let history = try await reopened.history(id)
    #expect(history.all == done.history)
    #expect(try history.epoch(1) == done.history[0])
    #expect(try history.epochs(in: 2...5) == Array(done.history[1...4]))
    #expect(throws: ExperimentError.missingEpoch) { try history.epoch(0) }
    #expect(throws: ExperimentError.missingEpoch) { try history.epochs(in: 28...31) }
    let accuracy = try #require(history.accuracy)
    let confusion = try #require(history.confusion)
    #expect(accuracy.count == 30 && confusion.count == 30 && history.loss.count == 30)
    for (i, metrics) in done.history.enumerated() {
        #expect(history.loss[i].training == metrics.training.dataLoss)
        #expect(history.loss[i].validation == metrics.validation.dataLoss)
        guard case .classification(let train, let a) = metrics.training.taskMetrics,
              case .classification(let valid, let b) = metrics.validation.taskMetrics
        else { Issue.record("缺少分类指标"); return }
        #expect(accuracy[i].training == train && accuracy[i].validation == valid)
        #expect(confusion[i].training == a && confusion[i].validation == b)
    }
    let epochs = try await reopened.availableModelEpochs(id)
    #expect(epochs == [29,30])
    let previous = try await reopened.inspect(id, savedEpoch: 29)
    #expect(previous.cursor.step == done.history[28].step)
    await #expect(throws: ExperimentError.modelUnavailable) { try await reopened.inspect(id, savedEpoch: 1) }
    await #expect(throws: ExperimentError.missingEpoch) { try await reopened.inspect(id, savedEpoch: 31) }
    try await reopened.rename(id, to: "Latest")
    let latest = try await reopened.availableModelEpochs(id)
    #expect(latest == [30])
    let stillThere = try await reopened.history(id)
    #expect(stillThere.all == done.history)
}

@Test func configurationEditsAreLimitedToDrafts() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let id = try await m.create(name: "Draft", config: .demo())
    let original = try await m.detail(id)
    let sine = try ExperimentConfig.demo(.sine)
    try await m.update(id, config: sine)
    let edited = try await m.detail(id)
    #expect(edited.id == id && edited.created == original.created && edited.config == sine)
    #expect(edited.classCounts.isEmpty && edited.cursor.step == 0)
    await #expect(throws: ExperimentError.incomplete) {
        try await m.createVariant(of: id, name: "Early", config: sine)
    }
    try await m.start(id)
    let done = try await m.wait(id)
    let history = try await m.history(id)
    #expect(history.accuracy == nil && history.confusion == nil && history.loss.count == 30)
    await #expect(throws: ExperimentError.invalidTransition) { try await m.update(id, config: .demo()) }
    let variant = try await m.createVariant(of: id, name: "Trial", config: .demo())
    let copy = try await m.detail(variant)
    #expect(copy.sourceID == id && copy.status == .ready && copy.history.isEmpty)
    let after = try await m.detail(id)
    #expect(after == done)
}
