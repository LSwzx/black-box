import Foundation
import Dispatch
import Testing
import NeuralEngine
import StorageCore
@testable import ExperimentCore

// 监听器可能来自后台清单任务或管理器，所有可变状态都在同一把锁内访问。
private final class Trace: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [Repository.Event] = []
    func record(_ event: Repository.Event) { lock.withLock { events.append(event) } }
    func count(_ event: Repository.Event) -> Int {
        lock.withLock { events.filter { $0 == event }.count }
    }
}

@Test func tenDigitSummariesAvoidRestoration() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let trace = Trace()
    let store = try FileStore(root: root)
    let m = ExperimentManager(repository: Repository(store: store, observe: { trace.record($0) }))
    for i in 0..<10 { _ = try await m.create(name: "MNIST \(i)", config: .demo(.mnist)) }
    let clock = ContinuousClock()
    let start = clock.now
    let list = try await m.list()
    print("MNIST-10", start.duration(to: clock.now), "snapshot", trace.count(.snapshot),
          "restore", trace.count(.restore))
    #expect(list.count == 10 && list.allSatisfy { $0.issue == nil && $0.status == .ready })
    #expect(trace.count(.summary) == 10)
    #expect(trace.count(.snapshot) == 0 && trace.count(.restore) == 0)
    let item = try #require(list.first)
    try await m.start(item.id)
    #expect(trace.count(.snapshot) == 1 && trace.count(.restore) == 1)
    try await m.cancel(item.id)

    // 保持长度不变的损坏只能由完整读取发现。列表不解码二进制文件。
    let other = try #require(list.last)
    let url = root.appendingPathComponent(other.id.uuidString + "/1/state.bin")
    var bytes = try Data(contentsOf: url)
    bytes[0] ^= 1
    try bytes.write(to: url)
    let summaries = try await m.list()
    #expect(summaries.count == 10 && trace.count(.snapshot) == 1)
    await #expect(throws: StorageError.corrupt) { try await m.detail(other.id) }
    let flagged = try await m.list()
    #expect(flagged.first { $0.id == other.id }?.issue == .damaged)
}

@Test func slowListDoesNotOwnTrainingActor() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try FileStore(root: root)
    let trace = Trace()
    let gate = DispatchSemaphore(value: 0)
    let m = ExperimentManager(repository: Repository(store: store, observe: { event in
        trace.record(event)
        if event == .summary && trace.count(.summary) == 1 {
            // 暂停与取消都完成后才允许列表继续，避免依赖机器速度。
            if gate.wait(timeout: .now() + 15) == .timedOut { Issue.record("列表阻塞了训练控制") }
        }
    }))
    let cfg = try ExperimentConfig.demo()
    for _ in 0..<5 { _ = try await m.create(name: "Other", config: cfg) }
    let train = try TrainingConfig(network: cfg.training.network, optimizer: cfg.training.optimizer,
                                   batchSize: 1, epochs: 500, seed: 42)
    let id = try await m.create(name: "Active", config: ExperimentConfig(dataset: .points, training: train))
    try await m.start(id)
    let pending = Task { try await m.list() }
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(5)
    while trace.count(.summary) == 0 && clock.now < deadline { await Task.yield() }
    try #require(trace.count(.summary) > 0)
    let start = clock.now
    try await m.pause(id)
    print("pause", start.duration(to: clock.now))
    try await m.resume(id)
    try await m.cancel(id)
    #expect(trace.count(.summary) == 1)
    gate.signal()
    let rows = try await pending.value
    #expect(rows.count == 6)
    let stopped = try await m.detail(id)
    #expect(stopped.status == .cancelled)
}
