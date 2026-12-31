import Testing
@testable import NeuralEngine

@Test func handBackward() throws {
    let net = try handNetwork()
    let before = net.parameters
    let batch = try Batch(features: matrix(2,1,[1,2]), targets: .regression(matrix(2,1,[0,0])))
    let r = try net.lossAndGradients(batch, l2: 0)
    #expect(r.dataLoss == 17)
    #expect(r.gradients[1].weight.values == [13,0,8,0])
    #expect(r.gradients[1].bias.values == [8])
    #expect(r.gradients[0].weight.values == [26,0,13,0])
    #expect(r.gradients[0].bias.values == [16,0,8,0])
    #expect(net.parameters == before)
}

@Test func batchAndPenalty() throws {
    let net = try handNetwork()
    func run(_ x: [Float], _ l2: Float) throws -> BatchResult {
        let y = try matrix(x.count,1,Array(repeating: 0, count: x.count))
        return try net.lossAndGradients(Batch(features: matrix(x.count,1,x), targets: .regression(y)), l2: l2)
    }
    let a = try run([1,2],0)
    let b = try run([1,2],0.125)
    let c = try run([1,2,1,2],0.125)
    #expect(b.regularizationLoss == 2)
    #expect(c.regularizationLoss == b.regularizationLoss)
    for i in net.layers.indices {
        #expect(b.gradients[i].bias == a.gradients[i].bias)
        #expect(b.gradients[i].weight == c.gradients[i].weight)
        #expect(b.gradients[i].bias == c.gradients[i].bias)
        let diff = try b.gradients[i].weight.subtracting(a.gradients[i].weight)
        #expect(try net.parameters[i].weight.scaled(by: 0.125) == diff)
    }
    #expect(throws: EngineError.self) { try run([1], -1) }
}
