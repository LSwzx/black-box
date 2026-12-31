import Testing
@testable import NeuralEngine

func config(_ task: LearningTask, _ activations: [Activation], width: Int = 4) throws -> NetworkConfig {
    try NetworkConfig(task: task, hidden: activations.map {
        try HiddenLayerConfig(width: width, activation: $0)
    })
}

func handNetwork() throws -> NeuralNetwork {
    try NeuralNetwork(config: config(.sine, [.relu]), parameters: [
        LayerParameters(weight: matrix(1,4,[1,-1,0,0]), bias: vector([0,0,1,-1])),
        LayerParameters(weight: matrix(4,1,[2,3,1,4]), bias: vector([0]))
    ])
}

@Test func handForward() throws {
    let model = try handNetwork()
    let x = try matrix(2,1,[1,2])
    let trace = try model.forwardForTraining(x)
    #expect(trace.activations[1].values == [1,0,1,0,2,0,1,0])
    #expect(trace.activations[2].values == [3,5])
    #expect(try model.predict(x) == trace.activations[2])
}

@Test func reproducibleInitialization() throws {
    var a = RandomStream(0)
    #expect(a.next() == 0xe220a8397b1dcdaf)
    var b = a
    var c = RandomStream(123)
    let spec = try config(.binaryPoints, [.relu,.sigmoid,.tanh], width: 64)
    let net = try NeuralNetwork(config: spec, random: &a)
    let same = try NeuralNetwork(config: spec, random: &b)
    let other = try NeuralNetwork(config: spec, random: &c)
    #expect(net.parameters == same.parameters)
    #expect(net.parameters != other.parameters)
    #expect(net.parameters.allSatisfy { $0.bias.values.allSatisfy { $0 == 0 } })
    #expect(try net.predict(matrix(1,2,[1,1])).shape == .matrix(rows: 1, columns: 1))
}

@Test func topologyValidation() throws {
    #expect(throws: EngineError.self) { try config(.sine, []) }
    #expect(throws: EngineError.self) { try config(.sine, [.linear]) }
    #expect(throws: EngineError.self) { try config(.sine, Array(repeating: .relu, count: 4)) }
    for n in [3,65] {
        #expect(throws: EngineError.self) { try config(.sine, [.relu], width: n) }
    }
}
