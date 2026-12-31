import Foundation
import Testing
@testable import NeuralEngine

func sineData(_ n: Int = 129) throws -> Dataset {
    let x = (0..<n).map { (2 * Float($0) / Float(n-1) - 1) * Float.pi }
    return try Dataset(name: "sine", version: 1, ids: Array(0..<n), features: matrix(n,1,x),
                       targets: .regression(matrix(n,1,x.map(Foundation.sin))))
}
func points() throws -> Dataset {
    var data: [Float] = []
    for i in 0..<80 { data += [i < 40 ? -1 : 1, Float(i % 40) / 39] }
    return try Dataset(name: "points", version: 1, ids: Array(0..<80), features: matrix(80,2,data),
                       targets: .classes((0..<80).map { $0 / 40 }))
}

@Test func partitionAndNormalization() throws {
    var stream = RandomStream(42)
    let data = try points()
    let p = try Partitions(data, task: .binaryPoints, policy: SplitPolicy(), random: &stream)
    #expect(p.training.count == 56)
    #expect(p.validation.count == 12)
    #expect((p.training + p.validation + p.test).sorted() == data.ids)
    let norm = try Preprocessing(data, training: p.training, task: .binaryPoints)
    var changed = data.features
    for i in p.validation + p.test { try changed.set(999, row: i, column: 0) }
    let other = try Dataset(name: "points", version: 1, ids: data.ids, features: changed, targets: data.targets)
    #expect(try Preprocessing(other, training: p.training, task: .binaryPoints) == norm)
    #expect(data.identity != other.identity)
    let batch = try data.batch([79,0][...], normalized: norm.apply(data.features))
    guard case .classes(let labels) = batch.targets else { Issue.record("labels"); return }
    #expect(labels == [1,0])
    #expect(batch.features.values[0] > 0)
    #expect(batch.features.values[2] < 0)
}
