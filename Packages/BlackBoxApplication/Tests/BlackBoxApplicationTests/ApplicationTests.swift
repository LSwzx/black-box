import Foundation
import Testing
import BlackBoxApplication

private func directory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
}

@Test func draftAndTrainingThroughSingleImport() async throws {
    let root = directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let app = try BlackBox(root: root)
    let id = try await app.experiments.create(name: "Draft", config: .demo(.sine))
    let layer = try HiddenLayer(width: 8, activation: .relu)
    let model = try Network(task: .binaryPoints, hidden: [layer])
    let training = try TrainingOptions(network: model, optimizer: .sgd(learningRate: 0.04),
                                       batchSize: 8, epochs: 4, seed: 14)
    let config = try Configuration(dataset: .points, training: training)
    try await app.experiments.update(id, config: config)
    try await app.experiments.rename(id, to: "Points")
    let list = try await app.experiments.list()
    #expect(list.count == 1 && list.first?.name == "Points")
    let stream = try await app.training.events(for: id)
    try await app.training.start(id)
    let done = try await app.training.wait(id)
    #expect(done.config == config && done.history.count == 4)
    var messages: [ProgressEvent] = []
    for await message in stream { messages.append(message) }
    #expect(messages.last?.metrics == done.finalMetrics)
    let history = try await app.training.history(id)
    #expect(history.all == done.history && history.accuracy?.count == 4)
    let retained = try await app.training.availableModelEpochs(id)
    #expect(retained == [3,4])
    let chart = try await app.analysis.inspect(id, savedEpoch: 3)
    let w = try await chart.weights(layer: 0)
    let sample = try await chart.activations(input: [0,1])
    #expect(w.columns == 8 && sample.layers[0].neuronValues.count == 8)
    #expect(try chart.cursor.step == history.epoch(3).step)
    let replay = try await app.experiments.reproduce(id, name: "Replay")
    let copy = try await app.training.wait(replay)
    #expect(copy.history == done.history)
    let comparison = try await app.experiments.compare(id, replay)
    #expect(comparison.differences.isEmpty)
    try await app.experiments.delete(replay)
    await #expect(throws: StorageFailure.missing) { try await app.experiments.detail(replay) }
}

@Test func controlAndErrorPropagation() async throws {
    let root = directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let app = try BlackBox(root: root)
    let config = try Configuration.demo(.sine)
    await #expect(throws: ExperimentFailure.invalidName) {
        try await app.experiments.create(name: "  ", config: config)
    }
    let id = try await app.experiments.create(name: "Wave", config: config)
    let charts = try await app.analysis.inspect(id)
    await #expect(throws: ComputationFailure.invalid("boundaryTask")) { try await charts.boundary() }
    await #expect(throws: ComputationFailure.invalid("layerIndex")) { try await charts.weights(layer: 3) }
    await #expect(throws: ExperimentFailure.invalidTransition) { try await app.training.resume(id) }
    try await app.training.start(id)
    try await app.training.pause(id)
    let fresh = try await app.experiments.restart(id, name: "New")
    let start = try await app.experiments.detail(fresh)
    #expect(start.status == .ready && start.sourceID == id)
    try await app.training.resume(id)
    try await app.training.cancel(id)
    let stopped = try await app.experiments.detail(id)
    #expect(stopped.status == .cancelled)
    let history = try await app.training.history(id)
    #expect(history.accuracy == nil && history.confusion == nil)
}

@Test func adviceRequiresConfirmedEvidence() async throws {
    let root = directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let app = try BlackBox(root: root)
    let id = try await app.experiments.openDemo()
    let original = try await app.experiments.detail(id)
    let report = try await app.analysis.diagnose(id)
    let advice = try #require(report.findings.first { $0.diagnosis == .overfitting })
    let config = try Configuration.demo()
    await #expect(throws: ExperimentFailure.confirmationRequired) {
        try await app.analysis.apply(advice, to: id, confirmed: false, name: "No", config: config)
    }
    await #expect(throws: AdviceError.unchangedConfiguration) {
        try await app.analysis.apply(advice, to: id, confirmed: true, name: "Same", config: original.config)
    }
    let draft = try await app.experiments.create(name: "Not trained", config: config)
    let insufficient = try await app.analysis.diagnose(draft)
    let finding = try #require(insufficient.findings.first)
    await #expect(throws: AdviceError.unrelatedOrInsufficient) {
        try await app.analysis.apply(finding, to: id, confirmed: true, name: "No", config: config)
    }
    let items = try await app.experiments.list()
    #expect(items.count == 2)
    let after = try await app.experiments.detail(id)
    #expect(after == original)
}

@Test func libraryRecoveryThroughApplication() async throws {
    let root = directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let app = try BlackBox(root: root)
    let id = try await app.experiments.create(name: "Source", config: .demo())
    try await app.experiments.rename(id, to: "New")
    try Data([0]).write(to: root.appendingPathComponent(id.uuidString + "/2/state.bin"))
    let list = try await app.experiments.list()
    let bad = try #require(list.first)
    let revision = try #require(bad.revision)
    #expect(bad.issue == .damaged)
    let restored = try await app.experiments.recoverPrevious(id, name: "Recovered")
    try await app.experiments.quarantine(id, expectedRevision: revision, confirmed: true)
    let good = try await app.experiments.list()
    #expect(good.map(\.id) == [restored])
}

@Test func readOnlyForwardTraceAcrossTasks() async throws {
    let root = directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let app = try BlackBox(root: root)
    for preset in Preset.allCases {
        let id = try await app.experiments.create(name: "Trace", config: .demo(preset))
        let charts = try await app.analysis.inspect(id)
        let sample = try #require(charts.sampleIDs.first)
        let trace = try await charts.forwardTrace(sampleID: sample)
        let original = try await charts.activations(input: trace.rawInput)
        #expect(trace.layers.dropFirst().map(\.neuronValues) == original.layers.map(\.neuronValues))
        #expect(trace.preactivations.last == original.rawOutput)
        #expect(trace.layers.count == original.layers.count + 1)
        let excluded = try #require((0..<500).first { !charts.sampleIDs.contains($0) })
        await #expect(throws: ComputationFailure.self) { try await charts.forwardTrace(sampleID: excluded) }
        switch preset {
        case .sine: #expect(trace.prediction == .value(original.rawOutput[0]))
        case .mnist:
            let highest = try #require(original.rawOutput.max())
            #expect(trace.prediction == .category(original.rawOutput.firstIndex(of: highest)!))
        default: #expect(trace.prediction == .category(original.rawOutput[0] >= 0 ? 1 : 0))
        }
        let after = try await app.experiments.detail(id)
        #expect(after.status == .ready && after.history.isEmpty && after.cursor.step == 0)
    }
}

@Test func pacedPauseResumeMatchesFullSpeed() async throws {
    let root = directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let api = try BlackBox(root: root)
    let base = try Configuration.demo(.noisyPoints)
    let options = try TrainingOptions(network: base.training.network, optimizer: base.training.optimizer,
                                      batchSize: 8, epochs: 4, seed: 42)
    let config = try Configuration(dataset: .noisyPoints, training: options)
    let id = try await api.experiments.create(name: "Observe", config: config)
    let stream = try await api.training.events(for: id)
    let before = try await api.analysis.inspect(id).boundary(resolution: 16)
    try await api.training.start(id, paced: true)
    var paused = false
    for await event in stream where event.kind == .epochCompleted {
        try await api.training.pause(id)
        let checkpoint = try await api.experiments.detail(id)
        #expect(checkpoint.status == .paused)
        #expect(checkpoint.history.count == event.epoch)
        let current = try await api.analysis.inspect(id).boundary(resolution: 16)
        #expect(current.grid != before.grid && current.samples == before.samples)
        paused = true
        break
    }
    try #require(paused)
    try await api.training.resume(id, paced: true)
    let observed = try await api.training.wait(id)
    let other = try await api.experiments.create(name: "Normal", config: config)
    try await api.training.start(other)
    let normal = try await api.training.wait(other)
    #expect(observed.status == .completed && observed.history == normal.history)
    for layer in 0...base.training.network.hidden.count {
        let first = try await api.analysis.inspect(id).weights(layer: layer)
        let second = try await api.analysis.inspect(other).weights(layer: layer)
        #expect(first == second)
    }
}
