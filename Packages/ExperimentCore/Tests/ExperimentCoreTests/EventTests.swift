import Foundation
import Testing
import NeuralEngine
import StorageCore
@testable import ExperimentCore

private func collect(_ stream: AsyncStream<ExperimentEvent>) async -> [ExperimentEvent] {
    var events: [ExperimentEvent] = []
    for await event in stream { events.append(event) }
    return events
}

private func eventConfig(epochs: Int = 4) throws -> ExperimentConfig {
    let spec = try ExperimentConfig.demo().training
    let config = try TrainingConfig(network: spec.network, optimizer: spec.optimizer,
                                    batchSize: 1, epochs: epochs, seed: 42)
    return try ExperimentConfig(dataset: .points, training: config)
}

@Test func orderedMulticastAndDurableEpochs() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let id = try await m.create(name: "Events", config: eventConfig())
    let a = try await m.events(for: id)
    let b = try await m.events(for: id)
    let ready = try await m.detail(id)
    #expect(ready.status == .ready)
    try await m.start(id)
    _ = try await m.wait(id)
    // 故意在训练结束后才消费，两位慢订阅者都应得到所有轮末事件。
    let events = await collect(a)
    let other = await collect(b)
    #expect(events == other)
    #expect(events.first?.kind == .trainingStarted && events.last?.kind == .trainingCompleted)
    #expect(events.last?.status == .completed)
    #expect(zip(events, events.dropFirst()).allSatisfy { $0.sequence < $1.sequence })
    #expect(events.allSatisfy { $0.experimentID == id && $0.totalEpochs == 4 && $0.totalBatches == 56 })
    let reopened = try ExperimentManager(root: root)
    let saved = try await reopened.detail(id)
    let epochs = events.filter { $0.kind == .epochCompleted }
    #expect(epochs.compactMap(\.metrics) == saved.history)
    #expect(events.last?.metrics == saved.finalMetrics)
    #expect(events.filter { $0.kind == .epochStarted }.map(\.epoch) == [1,2,3,4])
    for epoch in 1...4 {
        let rows = events.filter { $0.epoch == epoch && $0.kind != .trainingStarted && $0.kind != .trainingCompleted }
        #expect(rows.first?.kind == .epochStarted && rows.first?.batch == 0)
        #expect(rows.last?.kind == .epochCompleted && rows.last?.batch == 56)
        let updates = rows.filter { $0.kind == .batchProgress }
        #expect((1...8).contains(updates.count) && updates.last?.batch == 56)
        #expect(updates.allSatisfy { $0.metrics == nil && $0.status == .running })
    }
    await #expect(throws: ExperimentError.invalidTransition) { try await m.events(for: id) }
}

@Test func pauseResumeAndCancelEvents() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let id = try await m.create(name: "Controls", config: eventConfig(epochs: 20))
    let stream = try await m.events(for: id)
    try await m.start(id)
    try await m.pause(id)
    try await m.resume(id)
    try await m.cancel(id)
    let result = await collect(stream)
    let controls = result.filter { [.trainingPaused,.trainingResumed,.trainingCancelled].contains($0.kind) }
    #expect(controls.map(\.status) == [.paused,.running,.cancelled])
    #expect(controls.map(\.kind) == [.trainingPaused,.trainingResumed,.trainingCancelled])
    let saved = try await m.detail(id)
    #expect(result.last?.status == saved.status && saved.status == .cancelled)
    let ready = try await m.create(name: "Before", config: .demo())
    let before = try await m.events(for: ready)
    try await m.cancel(ready)
    let messages = await collect(before)
    #expect(messages.map(\.kind) == [.trainingCancelled])
}

@Test func cancellingListenerLeavesExperimentRunning() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let id = try await m.create(name: "Listener", config: .demo(.sine))
    let a = try await m.events(for: id)
    let b = try await m.events(for: id)
    let consumer = Task { await collect(a) }
    try await m.start(id)
    consumer.cancel()
    _ = await consumer.value
    let done = try await m.wait(id)
    let remaining = await collect(b)
    #expect(done.status == .completed && remaining.last?.kind == .trainingCompleted)
    #expect(remaining.filter { $0.kind == .epochCompleted }.count == done.history.count)
    #expect(remaining.last?.metrics?.validation.taskMetrics.accuracy == nil)
}

@Test func numericalFailureTerminatesEvents() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let spec = try ExperimentConfig.demo(.sine).training.network
    let config = try TrainingConfig(network: spec, optimizer: .sgd(learningRate: .greatestFiniteMagnitude),
                                    batchSize: 1, epochs: 3, seed: 42)
    let id = try await m.create(name: "Fault", config: ExperimentConfig(dataset: .sine, training: config))
    let stream = try await m.events(for: id)
    try await m.start(id)
    await #expect(throws: EngineError.self) { try await m.wait(id) }
    let messages = await collect(stream)
    let reopened = try ExperimentManager(root: root)
    let saved = try await reopened.detail(id)
    #expect(messages.last?.kind == .trainingFailed && messages.last?.status == .failed)
    #expect(messages.last?.failure == saved.failure && saved.failure != nil)
    #expect(!messages.contains { $0.kind == .trainingCompleted })
}

@Test func checkpointConflictReportsActualEpochAndAllowsRetry() async throws {
    for failedEpoch in [1, 3] {
        let root = tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try FileStore(root: root)
        let marker = root.appendingPathComponent("inject")
        try Data([1]).write(to: marker)
        let m = ExperimentManager(repository: Repository(store: store, observe: { event in
            guard case .willSave(let id, let previous) = event, previous == failedEpoch + 1,
                  FileManager.default.fileExists(atPath: marker.path) else { return }
            // 在真实写入之前占用下一代，避免靠线程调度或睡眠制造失败。
            let dir = root.appendingPathComponent(id.uuidString + "/" + String(previous + 1))
            do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false) }
            catch { Issue.record("创建冲突目录失败") }
        }))
        let config = try eventConfig(epochs: 3)
        let id = try await m.create(name: "Retry", config: config)
        let stream = try await m.events(for: id)
        try await m.start(id)
        await #expect(throws: StorageError.conflict) { try await m.wait(id) }
        let first = await collect(stream)
        let event = try #require(first.last)
        #expect(event.kind == .trainingFailed && event.status == .interrupted)
        #expect(event.epoch == failedEpoch && event.batch == event.totalBatches)
        #expect(event.failure?.code == .checkpointFailure && event.failure?.operation == .checkpoint)
        #expect(event.failure?.epoch == failedEpoch && event.failure?.batchOffset == 56)
        #expect(event.metrics == nil && !first.contains { $0.kind == .trainingCompleted })
        try FileManager.default.removeItem(at: marker)
        let dir = root.appendingPathComponent(id.uuidString + "/" + String(failedEpoch + 2))
        try FileManager.default.removeItem(at: dir)
        let durable = try await m.detail(id)
        let rows = try await m.list()
        #expect(durable.status == .interrupted && rows.first?.status == .interrupted)
        #expect(durable.cursor == event.recoveryCursor && durable.continuation == .resumeExactly)
        #expect(durable.history.count == failedEpoch - 1 && durable.failure == nil)
        let retry = try await m.events(for: id)
        try await m.resume(id)
        let done = try await m.wait(id)
        let second = await collect(retry)
        #expect(second.first?.kind == .trainingResumed && second.last?.kind == .trainingCompleted)
        let completed = (first + second).filter { $0.kind == .epochCompleted }
        #expect(completed.compactMap(\.metrics) == done.history && done.history.count == 3)
        let copy = try await m.reproduce(id, name: "Uninterrupted")
        let control = try await m.wait(copy)
        #expect(done.history == control.history)
        let snapshot = try await m.savedSnapshot(id)
        let expected = try await m.savedSnapshot(copy)
        #expect(snapshot == expected)
    }
}
