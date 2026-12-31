import Foundation
import Testing
import NeuralEngine
import ExperimentCore
import ResearchCore
import StorageCore

private func directory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("BlackBox-" + UUID().uuidString)
}

@Test func bundledExperiment() async throws {
    let root = directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = try ExperimentManager(root: root)
    let id = try await manager.importCompletedDemo()
    let record = try await manager.detail(id)
    #expect(record.history.count == 60 && record.status == .completed)
    let report = Researcher.analyze(record.summary)
    #expect(report.findings.contains { $0.diagnosis == .overfitting })
    try await manager.rename(id, to: "Saved")
    let again = try await manager.importCompletedDemo()
    let renamed = try await manager.detail(again)
    #expect(again == id && renamed.name == "Saved")
}

@Test func fullWorkflow() async throws {
    let root = directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let config = try ExperimentConfig.demo(.noisyPoints)
    let id: UUID
    do {
        let manager = try ExperimentManager(root: root)
        id = try await manager.create(name: "Generalization", config: config)
        try await manager.start(id)
        let record = try await manager.wait(id)
        #expect(record.status == .completed)
    }
    let manager = try ExperimentManager(root: root)
    let original = try await manager.detail(id)
    let before = try FileStore(root: root).load(id)
    let snapshot = try await manager.savedSnapshot(id)
    #expect(snapshot.history == original.history)
    #expect(original.history.count == config.training.epochs)
    let summary = original.summary
    let report = Researcher.analyze(summary)
    print("诊断=\(report.findings.map { $0.diagnosis.rawValue }) 窗口=\(summary.curve.suffix(3))")
    let finding = try #require(report.findings.first { $0.diagnosis == .overfitting })
    #expect(finding.confidence == .possible)
    #expect(finding.evidence == [.epochs(Array(summary.curve.suffix(3)))])
    #expect(report == Researcher.analyze(summary))
    #expect(try FileStore(root: root).load(id) == before)
    let after = try await manager.detail(id)
    #expect(after == original)
    let replica = try await manager.reproduce(id, name: "Replay")
    let repeated = try await manager.wait(replica)
    let comparison = try await manager.compare(id, replica)
    #expect(repeated.config == config && repeated.dataset == original.dataset)
    #expect(comparison.sameEvaluation && comparison.differences.isEmpty)
    #expect(comparison.first.history == comparison.second.history)
    #expect(comparison.validationLossChange == 0)
    let replay = try await manager.savedSnapshot(replica)
    #expect(snapshot == replay)

    // 模拟用户确认后自行调整 L2。研究器只输出值，不持有会话。
    let previous = config.training
    let adjusted = try TrainingConfig(network: previous.network, optimizer: previous.optimizer,
        batchSize: previous.batchSize, epochs: 12, l2: 0.01, seed: previous.seed, split: previous.split)
    let trial = try await manager.create(name: "Adjusted",
        config: ExperimentConfig(dataset: .noisyPoints, training: adjusted))
    try await manager.start(trial)
    _ = try await manager.wait(trial)
    let comparison2 = try await manager.compare(id, trial)
    #expect(Set(comparison2.differences) == [.epochs,.l2])
    #expect(comparison2.first.history.count == 60 && comparison2.second.history.count == 12)
    #expect(comparison2.validationLossChange != nil)
    let unchanged = try await manager.detail(id)
    #expect(unchanged == original)
}

@Test func corruptAndRestore() async throws {
    let root = directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let id = try await m.create(name: "Recovery", config: .demo())
    try await m.start(id)
    let complete = try await m.wait(id)
    let files = try FileStore(root: root).load(id)
    let url = root.appendingPathComponent(id.uuidString + "/" + String(files.revision) + "/state.bin")
    try files.snapshot.prefix(20).write(to: url)
    await #expect(throws: StorageError.corrupt) { try await m.detail(id) }
    let recovered = try await m.recoverPrevious(id, name: "Recovered")
    let previous = try await m.detail(recovered)
    #expect(previous.status == .paused && previous.history.count == complete.history.count - 1)
    try await m.resume(recovered)
    let final = try await m.wait(recovered)
    #expect(final.history == complete.history)
    #expect(Researcher.analyze(final.summary).experimentID == recovered.uuidString)
}

@Test func pausedReload() async throws {
    let root = directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let id = try await m.create(name: "Sine", config: .demo(.sine))
    try await m.start(id)
    try await m.pause(id)
    let saved = try await m.savedSnapshot(id)
    let reopened = try ExperimentManager(root: root)
    let state = try await reopened.savedSnapshot(id)
    #expect(state == saved)
    try await reopened.resume(id)
    let record = try await reopened.wait(id)
    #expect(record.summary.curve.allSatisfy { $0.validationAccuracy == nil })
    let findings = Researcher.analyze(record.summary).findings
    #expect(!findings.contains { $0.diagnosis == .imbalance || $0.diagnosis == .confusion })
}
