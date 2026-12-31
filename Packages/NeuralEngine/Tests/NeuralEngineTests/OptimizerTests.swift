import Foundation
import Testing
@testable import NeuralEngine

@Test func sgdAndOverflow() throws {
    let p = try LayerParameters(weight: matrix(1,1,[2]), bias: vector([1]))
    let opt = try Optimizer(config: .sgd(learningRate: 0.01), parameters: [p])
    let g = try LayerGradient(weight: matrix(1,1,[3.2]), bias: vector([-1]))
    let result = try opt.proposedUpdate(parameters: [p], gradients: [g])
    #expect(abs(result.parameters[0].weight.values[0] - 1.968) < 1e-6)
    #expect(result.parameters[0].bias.values[0] == 1.01)
    #expect(result.state == .sgd)
    let huge = try Optimizer(config: .sgd(learningRate: .greatestFiniteMagnitude), parameters: [p])
    #expect(throws: EngineError.self) { try huge.proposedUpdate(parameters: [p], gradients: [g]) }
    #expect(throws: EngineError.self) { try OptimizerConfig.adam(learningRate: 0).validate() }
    #expect(throws: EngineError.self) { try OptimizerConfig.adam(learningRate: 1, beta1: 1).validate() }
}

@Test func adamTwoSteps() throws {
    let p = try LayerParameters(weight: matrix(1,1,[2]), bias: vector([1]))
    let spec = OptimizerConfig.adam(learningRate: 0.01)
    let adam = try Optimizer(config: spec, parameters: [p,p])
    func gradients(_ x: Float) throws -> [LayerGradient] {
        try Array(repeating: LayerGradient(weight: matrix(1,1,[x]), bias: vector([0])), count: 2)
    }
    let a = try adam.proposedUpdate(parameters: [p,p], gradients: gradients(2))
    guard case let .adam(t,m,v) = a.state else { Issue.record("Adam"); return }
    #expect(t == 1)
    #expect(abs(m[0].weight.values[0] - 0.2) < 1e-6)
    #expect(abs(v[1].weight.values[0] - 0.004) < 1e-6)
    #expect(abs(a.parameters[0].weight.values[0] - 1.99) < 1e-6)
    let restored = try JSONDecoder().decode(OptimizerState.self, from: JSONEncoder().encode(a.state))
    let next = try Optimizer(config: spec, parameters: a.parameters, restoring: restored, step: 1)
    let b = try next.proposedUpdate(parameters: a.parameters, gradients: gradients(-1))
    guard case let .adam(step,first,second) = b.state else { Issue.record("Adam"); return }
    #expect(step == 2)
    #expect(abs(first[0].weight.values[0] - 0.08) < 1e-6)
    #expect(abs(second[0].weight.values[0] - 0.004996) < 1e-6)
    let expected = 1.99 - 0.01 * (0.08 / 0.19) / (sqrt(0.004996 / 0.001999) + 1e-8)
    #expect(abs(Double(b.parameters[0].weight.values[0]) - expected) < 1e-6)
    #expect(b.parameters[0].bias == p.bias)
    #expect(throws: EngineError.self) { try Optimizer(config: spec, parameters: [p,p], restoring: restored) }
}
