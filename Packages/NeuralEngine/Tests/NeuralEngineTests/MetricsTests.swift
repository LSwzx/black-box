import Testing
@testable import NeuralEngine

@Test func weightedLossAndMAE() throws {
    var m = Metrics(.sine)
    try m.accumulate(output: matrix(4,1,[1,1,1,1]), targets: .regression(matrix(4,1,[0,0,0,0])))
    try m.accumulate(output: matrix(1,1,[-3]), targets: .regression(matrix(1,1,[0])))
    let r = try m.finish()
    #expect(r.count == 5)
    #expect(r.dataLoss == 2.6)
    #expect(r.taskMetrics == .regression(mae: 1.4))
}

@Test func confusionOrientation() throws {
    var m = Metrics(.binaryPoints)
    try m.accumulate(output: matrix(4,1,[-1,0,1,1]), targets: .classes([0,0,1,1]))
    let r = try m.finish()
    #expect(r.taskMetrics == .classification(accuracy: 0.75, confusion: [[1,1],[0,2]]))
    var ten = Metrics(.mnist)
    try ten.accumulate(output: matrix(1,10,Array(repeating: 0, count: 10)), targets: .classes([9]))
    guard case let .classification(a,c) = try ten.finish().taskMetrics else { Issue.record("task"); return }
    #expect(a == 0 && c[9][0] == 1)
}
