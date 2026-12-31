import Foundation
import Testing
@testable import NeuralEngine

private func roundTrip<T: Codable>(_ x: T) throws -> T {
    try JSONDecoder().decode(T.self, from: JSONEncoder().encode(x))
}

@Test func modelRoundTrip() throws {
    let data = try points()
    var trainer = try makeTrainer(.binaryPoints, data, epochs: 2, seed: .max)
    try finish(&trainer)
    let model = try roundTrip(trainer.modelSnapshot())
    #expect(model == trainer.modelSnapshot())
    let expected = try trainer.network.predict(trainer.normalized)
    #expect(try model.predict(data.features) == expected)
    let completed = try Trainer(restoring: roundTrip(trainer.trainingSnapshot()), dataset: data)
    #expect(completed.cursor.phase == .completed)
    #expect(try completed.evaluateTest() == trainer.evaluateTest())
}

@Test func resumeAtBoundaries() throws {
    let data = try sineData(13)
    for opt in [OptimizerConfig.adam(learningRate: 0.01), .sgd(learningRate: 0.01)] {
        var baseline = try makeTrainer(.sine, data, epochs: 3, batch: 4, opt: opt)
        var snapshots: [TrainingSnapshot] = []
        while baseline.cursor.phase != .completed {
            snapshots.append(baseline.trainingSnapshot())
            _ = try baseline.advance()
        }
        let final = baseline.trainingSnapshot()
        // 每个批边界以及评估的每一块都保存并恢复。
        for snapshot in snapshots {
            var t = try Trainer(restoring: roundTrip(snapshot), dataset: data)
            #expect(t.trainingSnapshot() == snapshot)
            if t.cursor.phase == .training {
                _ = try t.advance()
                let next = try #require(snapshots.first { $0.cursor.step == snapshot.cursor.step+1 })
                #expect(t.trainingSnapshot() == next)
            }
            try finish(&t)
            #expect(t.trainingSnapshot() == final)
        }
    }
}

@Test func invalidCheckpoint() throws {
    let data = try points()
    var trainer = try makeTrainer(.binaryPoints, data, epochs: 2)
    _ = try trainer.advance()
    try trainer.pause()
    let snapshot = trainer.trainingSnapshot()
    #expect(throws: EngineError.self) { try Trainer(restoring: snapshot, dataset: sineData()) }
    let bytes = try JSONEncoder().encode(snapshot)
    for key in ["version", "cursor", "permutation", "optimizer", "random", "history"] {
        var object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        switch key {
        case "version": object[key] = 99
        case "cursor": object[key] = ["phase":"training","epoch":1,"nextOffset":7,"step":1]
        case "permutation": object[key] = Array(repeating: 0, count: snapshot.permutation.count)
        default: object.removeValue(forKey: key)
        }
        let damaged = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: (any Error).self) {
            let decoded = try JSONDecoder().decode(TrainingSnapshot.self, from: damaged)
            _ = try Trainer(restoring: decoded, dataset: data)
        }
    }
}

@Test func failedUpdateIsAtomic() throws {
    var t = try makeTrainer(.sine, sineData(), epochs: 1, batch: 1,
                            opt: .sgd(learningRate: .greatestFiniteMagnitude))
    var failed = false
    while t.cursor.phase == .training {
        let saved = t.trainingSnapshot()
        do { _ = try t.advance() }
        catch EngineError.numericalFailure(let epoch, let offset, _, _) {
            #expect(epoch == saved.cursor.epoch && offset == saved.cursor.nextOffset)
            #expect(t.trainingSnapshot() == saved)
            failed = true
            break
        }
    }
    #expect(failed)
}
