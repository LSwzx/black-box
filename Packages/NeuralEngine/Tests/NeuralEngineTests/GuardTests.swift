import Testing
@testable import NeuralEngine

@Test func penaltyEntersAdamMoments() throws {
    let net = try handNetwork()
    let x = try matrix(2,1,[1,2])
    let b = try Batch(features: x, targets: .regression(net.predict(x)))
    let gradients = try net.lossAndGradients(b, l2: 0.1).gradients
    let opt = try Optimizer(config: .adam(learningRate: 0.001), parameters: net.parameters)
    let result = try opt.proposedUpdate(parameters: net.parameters, gradients: gradients)
    guard case .adam(_,let first,let second) = result.state else { Issue.record("Adam"); return }
    #expect(abs(first[0].weight.values[0] - 0.01) < 1e-6)
    #expect(abs(second[0].weight.values[0] - 0.00001) < 1e-8)
    #expect(first[0].bias.values.allSatisfy { $0 == 0 })
    #expect(result.parameters[0].bias == net.parameters[0].bias)
}

@Test func rejectInvalidInputs() throws {
    let net = try config(.sine, [.tanh])
    let opt = OptimizerConfig.sgd(learningRate: 0.1)
    for (batch,epochs,l2): (Int,Int,Float) in [(0,1,0),(1,0,0),(1,1,-1),(1,1,.nan)] {
        #expect(throws: EngineError.self) {
            try TrainingConfig(network: net, optimizer: opt, batchSize: batch, epochs: epochs, l2: l2, seed: 1)
        }
    }
    #expect(throws: EngineError.self) { try makeTrainer(.sine, sineData(6), epochs: 1) }
    #expect(throws: EngineError.self) { try makeTrainer(.binaryPoints, sineData(), epochs: 1) }
    #expect(throws: EngineError.self) {
        try Dataset(name: "duplicate", version: 1, ids: [1,1], features: matrix(2,1,[1,2]),
                    targets: .regression(matrix(2,1,[0,0])))
    }
}

@Test func lastBatchAndLargeBatch() throws {
    var t = try makeTrainer(.sine, sineData(11), epochs: 2, batch: 4)
    #expect(t.partitions.training.count == 9)
    for expected in [4,8,9] {
        _ = try t.advance()
        #expect(t.cursor.nextOffset == expected)
    }
    try finish(&t)
    #expect(t.cursor.step == 6)
    var single = try makeTrainer(.binaryPoints, points(), epochs: 1, batch: .max)
    try finish(&single)
    #expect(single.cursor.step == 1)
}
