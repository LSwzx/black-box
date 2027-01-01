import Foundation
import Testing
import BlackBoxApplication

/// 仅通过应用入口运行完整展示流程。耗时不包含界面绘制和用户决策。
@Test func offlineApplicationDemo() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let clock = ContinuousClock()
    let start = clock.now
    let app = try BlackBox(root: root)
    let id = try await app.experiments.openDemo()
    let original = try await app.experiments.detail(id)
    let history = try await app.training.history(id)
    #expect(original.status == .completed && original.config.dataset == .noisyPoints)
    #expect(history.loss.count == 60 && history.loss.last?.validation == original.finalMetrics?.validation.dataLoss)
    let view = try await app.analysis.inspect(id)
    let boundary = try await view.boundary()
    #expect(boundary.grid.count == 4096 && boundary.samples.count == 72)
    #expect(boundary.samples.map(\.id) == view.sampleIDs)
    #expect(boundary.samples.filter { $0.label == 0 }.count == 34)
    #expect(boundary.samples.filter { $0.label == 1 }.count == 38)
    let hidden = try #require((0..<100).first { !view.sampleIDs.contains($0) })
    await #expect(throws: ComputationFailure.invalid("sampleID")) {
        try await view.activations(sampleIDs: [hidden])
    }
    let sample = try #require(boundary.samples.first)
    let activation = try await view.activations(sampleIDs: [sample.id])
    let raw = try await view.activations(input: [sample.x, sample.y])
    let weights = try await view.weights(layer: 0)
    #expect(activation.first?.layers == raw.layers && weights.columns == raw.layers[0].neuronValues.count)
    let report = try await app.analysis.diagnose(id)
    let advice = try #require(report.findings.first { $0.diagnosis == .overfitting })
    #expect(advice.confidence == .possible && !advice.evidence.isEmpty)
    let previous = original.config.training
    let adjusted = try TrainingOptions(network: previous.network, optimizer: previous.optimizer,
        batchSize: previous.batchSize, epochs: 12, l2: 0.01, seed: previous.seed, split: previous.split)
    let options = try Configuration(dataset: original.config.dataset, training: adjusted)
    let trial = try await app.analysis.apply(advice, to: id, confirmed: true, name: "L2 trial", config: options)
    let ready = try await app.experiments.detail(trial)
    #expect(ready.status == .ready && ready.sourceID == id && ready.history.isEmpty)
    let events = try await app.training.events(for: trial)
    try await app.training.start(trial)
    var epochs = [Int]()
    for await event in events where event.kind == .epochCompleted { epochs.append(event.epoch) }
    #expect(epochs == Array(1...12))
    let completed = try await app.training.wait(trial)
    let comparison = try await app.experiments.compare(id, trial)
    #expect(comparison.first == original && comparison.second == completed)
    #expect(comparison.sameEvaluation)
    // 随包预设由 Release 生成。异环境复跑必须报告额外的环境差异。
    if original.environment == completed.environment {
        #expect(Set(comparison.differences) == [.l2,.epochs])
    } else {
        #expect(Set(comparison.differences) == [.l2,.epochs,.environment])
    }
    let change = try #require(comparison.validationLossChange)
    print("application-demo seconds=\(start.duration(to: clock.now)) delta=\(change)")
}
