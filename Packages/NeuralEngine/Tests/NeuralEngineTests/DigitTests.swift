import Foundation
import Testing
@testable import NeuralEngine

@Test func offlineDigits() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Fixtures/mnist.bin")
    let data = try Data(contentsOf: url)
    try #require(data.count == 500 * 785)
    var labels: [Int] = []
    var pixels: [Float] = []
    for i in 0..<500 {
        let start = i * 785
        labels.append(Int(data[start]))
        pixels.append(contentsOf: data[(start+1)..<(start+785)].map(Float.init))
    }
    let digits = try Dataset(name: "mnist-40-10", version: 1, ids: Array(0..<500),
                             features: matrix(500,784,pixels), targets: .classes(labels),
                             reservedTestIDs: Array(400..<500))
    var t = try makeTrainer(.mnist, digits, epochs: 30, batch: 32)
    #expect(t.partitions.test == Array(400..<500))
    #expect(t.partitions.training.count == 340 && t.partitions.validation.count == 60)
    let initial = try t.evaluate(t.partitions.training)
    try finish(&t)
    let result = try #require(t.history.last)
    guard case .classification(let accuracy, let confusion) = result.validation.taskMetrics
    else { Issue.record("task"); return }
    print("metrics=mnist initialTrain=\(initial.dataLoss) finalTrain=\(result.training.dataLoss) validationAccuracy=\(accuracy)")
    #expect(result.training.dataLoss < initial.dataLoss)
    #expect(accuracy > 0.70)
    #expect(confusion.count == 10)
    #expect(confusion.allSatisfy { $0.reduce(0,+) == 6 })
}

@Test func syntheticTenClasses() throws {
    var features = [Float](repeating: 0, count: 100 * 784)
    for i in 0..<100 { features[i*784 + i%10] = 255 }
    let dataset = try Dataset(name: "oneHot", version: 1, ids: Array(0..<100),
                              features: matrix(100,784,features), targets: .classes((0..<100).map { $0%10 }),
                              reservedTestIDs: Array(80..<100))
    var t = try makeTrainer(.mnist, dataset, epochs: 3, batch: 35)
    let initial = try t.evaluate(t.partitions.training)
    try finish(&t)
    let final = try #require(t.history.last)
    #expect(final.training.dataLoss < initial.dataLoss)
}
