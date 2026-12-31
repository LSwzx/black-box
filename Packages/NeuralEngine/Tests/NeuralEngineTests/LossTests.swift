import Foundation
import Testing
@testable import NeuralEngine

@Test func activations() throws {
    let z = try vector([-1000,0,1000])
    let one = try vector([1,1,1])
    for (f, a, d): (Activation, [Float], [Float]) in [
        (.relu, [0,0,1000], [0,0,1]), (.sigmoid, [0,0.5,1], [0,0.25,0]),
        (.tanh, [-1,0,1], [0,1,0]), (.linear, [-1000,0,1000], [1,1,1])
    ] {
        let y = try f.apply(z)
        #expect(y == (try vector(a)))
        #expect(try f.backward(upstream: one, z: z, output: y) == vector(d))
    }
}
@Test func mseAndBinary() throws {
    let mse = try LossFunction.mse.valueAndGradient(output: matrix(2,1,[1,3]),
                                                    targets: .regression(matrix(2,1,[0,1])))
    #expect(mse.dataLoss == 2.5)
    #expect(mse.gradient.values == [1,2])
    let b = LossFunction.binaryLogits
    let result = try b.valueAndGradient(output: matrix(2,1,[0,0]), targets: .classes([0,1]))
    #expect(abs(result.dataLoss - log(Float(2))) < 1e-6)
    #expect(result.gradient.values == [0.25,-0.25])
    #expect(try b.value(output: matrix(2,1,[1000,-1000]), targets: .classes([0,1])) == 1000)
    #expect(throws: EngineError.self) { try b.value(output: matrix(1,1,[0]), targets: .classes([2])) }
}
@Test func stableMulticlass() throws {
    let ce = LossFunction.multiclassLogits
    let y = Targets.classes([3])
    let zeros = try matrix(1,10,Array(repeating: 0, count: 10))
    let result = try ce.valueAndGradient(output: zeros, targets: y)
    #expect(abs(result.dataLoss - log(Float(10))) < 1e-6)
    #expect(abs(result.gradient.values.reduce(0,+)) < 1e-6)
    #expect(result.gradient.values[3] == -0.9)
    #expect(try ce.value(output: zeros.adding(1000), targets: y) == result.dataLoss)
    let extreme = try matrix(1,10,[1000,0,0,-1000,0,0,0,0,0,0])
    #expect(try ce.value(output: extreme, targets: y) == 2000)
    #expect(throws: EngineError.self) { try ce.value(output: zeros, targets: .classes([10])) }
}
