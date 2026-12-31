import Foundation
import Testing
import NeuralEngine
import StorageCore
@testable import ExperimentCore

@Test func lifecycle() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = try ExperimentManager(root: root)
    let id = try await manager.create(name: "A", config: .demo())
    try await manager.rename(id, to: "Baseline")
    try await manager.start(id)
    let first = try await manager.wait(id)
    #expect(first.status == .completed && first.history.count == 30)
    #expect(first.name == "Baseline" && first.seconds > 0)
    let reopened = try ExperimentManager(root: root)
    let loaded = try await reopened.detail(id)
    #expect(loaded == first)
    let copy = try await reopened.reproduce(id, name: "B")
    let second = try await reopened.wait(copy)
    #expect(second.sourceID == id && second.history == first.history)
    let comparison = try await reopened.compare(id, copy)
    #expect(comparison.differences.isEmpty && comparison.validationLossChange == 0)
    let list = try await reopened.list()
    #expect(list.count == 2)
    try await reopened.delete(copy)
    let remaining = try await reopened.list()
    #expect(remaining.map(\.id) == [id])
}

@Test func controlSafety() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let id = try await m.create(name: "Pause", config: .demo(.sine))
    try await m.start(id)
    try await m.pause(id)
    let paused = try await m.detail(id)
    #expect(paused.status == .paused)
    let reopened = try ExperimentManager(root: root)
    try await reopened.resume(id)
    try await reopened.cancel(id)
    let stopped = try await reopened.detail(id)
    #expect(stopped.status == .cancelled)
    await #expect(throws: ExperimentError.invalidTransition) { try await reopened.resume(id) }
    await #expect(throws: ExperimentError.incomplete) { try await reopened.reproduce(id, name: "No") }
}

@Test func interruptionAtCommittedBatch() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let repo = try Repository(store: FileStore(root: root))
    var entry = try repo.initial(.demo(), name: "Interrupted")
    var t = try Trainer(restoring: entry.snapshot, dataset: BuiltIn.points.load())
    _ = try t.advance()
    entry.record.status = .running
    entry.record.cursor = t.cursor
    entry.snapshot = t.trainingSnapshot()
    try repo.save(&entry)
    let m = try ExperimentManager(root: root)
    let id = entry.record.id
    let before = try await m.detail(id)
    #expect(before.status == .interrupted && before.cursor.step == 1)
    try await m.resume(id)
    let after = try await m.wait(id)
    while t.cursor.phase != .completed { _ = try t.advance() }
    let saved = try await m.savedSnapshot(id)
    #expect(after.status == .completed && saved == t.trainingSnapshot())
}

@Test func compareDifferentTasks() async throws {
    let root = tempFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let m = try ExperimentManager(root: root)
    let a = try await m.create(name: "A", config: .demo())
    let b = try await m.create(name: "B", config: .demo(.sine))
    for id in [a,b] {
        try await m.start(id)
        _ = try await m.wait(id)
    }
    let result = try await m.compare(a,b)
    #expect(!result.sameEvaluation && result.validationLossChange == nil)
    #expect(result.differences.contains(.loss))
    #expect(result.second.summary.curve.allSatisfy { $0.validationAccuracy == nil })
}
