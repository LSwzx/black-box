import Foundation
import Testing
@testable import NeuralEngine

// 参考实现只读取原始数据，独立执行 Double 标量前向，不调用生产算子。
private struct Reference {
    var weights: [[Double]]
    var biases: [[Double]]
    let functions: [Activation]
    let inputs: [[Double]]
    let targets: [Double]
    let task: LearningTask
    let lambda: Double

    func evaluate() -> (loss: Double, mask: [Bool]) {
        var total = 0.0
        var mask: [Bool] = []
        for (row, input) in inputs.enumerated() {
            var a = input
            for l in functions.indices {
                var z = biases[l]
                for i in a.indices where a[i] != 0 {
                    for j in z.indices { z[j] += a[i] * weights[l][i*z.count+j] }
                }
                a = z.map { v in
                    switch functions[l] {
                    case .linear: return v
                    case .sigmoid: return 1 / (1 + exp(-v))
                    case .tanh: return tanh(v)
                    case .relu:
                        mask.append(v > 0)
                        return max(0, v)
                    }
                }
            }
            let y = targets[row]
            switch task {
            case .sine: total += (a[0]-y)*(a[0]-y)
            case .binaryPoints: total += log1p(exp((1-2*y)*a[0]))
            case .mnist:
                let truth = a[Int(y)]
                total += log(a.reduce(0.0) { $0 + exp($1 - truth) })
            }
        }
        var squares = 0.0
        if lambda > 0 {
            for layer in weights { for w in layer { squares += w*w } }
        }
        return (total / Double(inputs.count) + lambda * squares / 2, mask)
    }
}

private func check(_ task: LearningTask, _ functions: [Activation], _ lambda: Float,
                   rows: Int, width: Int, seed: UInt64) throws {
    let spec = try config(task, functions, width: width)
    var random = RandomStream(seed)
    let initial = try NeuralNetwork(config: spec, random: &random)
    let params = try initial.parameters.enumerated().map { i, p in
        // 温和的权重和偏置使 ReLU 远离零点，负分支另有手算夹具。
        let w = try p.weight.scaled(by: 0.18)
        return try LayerParameters(weight: w, bias: p.bias.adding(i < functions.count ? 0.55 : -0.09))
    }
    let model = try NeuralNetwork(config: spec, parameters: params)
    var x = [[Float]](repeating: Array(repeating: 0, count: task.inputs), count: rows)
    for i in x.indices {
        x[i][0] = Float(i+1) * 0.12
        if task.inputs > 1 { x[i][task.inputs-1] = -0.21 }
    }
    let y: [Float] = (0..<rows).map { task == .sine ? Float($0) * 0.1 : Float($0 % 2) }
    let targets: Targets = task == .sine ? .regression(try matrix(rows,1,y)) : .classes(y.map(Int.init))
    let batch = try Batch(features: matrix(rows,task.inputs,x.flatMap { $0 }), targets: targets)
    let r = try model.lossAndGradients(batch, l2: lambda)
    var ref = Reference(weights: params.map { $0.weight.values.map(Double.init) },
                        biases: params.map { $0.bias.values.map(Double.init) },
                        functions: functions + [.linear], inputs: x.map { $0.map(Double.init) },
                        targets: y.map(Double.init), task: task, lambda: Double(lambda))
    let baseline = ref.evaluate()
    #expect(abs(baseline.loss - Double(r.dataLoss + r.regularizationLoss)) < 1e-5)
    var worst = 0.0
    var count = 0
    var floatWorst = 0.0
    for l in params.indices {
        for bias in [true, false] {
            let tensor = bias ? params[l].bias : params[l].weight
            let grad = bias ? r.gradients[l].bias : r.gradients[l].weight
            for index in tensor.values.indices {
                let theta = Double(tensor.values[index])
                let h = max(1, abs(theta)) * 1e-5
                func evaluate(_ value: Double) -> (loss: Double, mask: [Bool]) {
                    if bias { ref.biases[l][index] = value } else { ref.weights[l][index] = value }
                    return ref.evaluate()
                }
                let plus = evaluate(theta+h)
                let minus = evaluate(theta-h)
                if bias { ref.biases[l][index] = theta } else { ref.weights[l][index] = theta }
                let numeric = (plus.loss - minus.loss) / (2*h)
                let analytic = Double(grad.values[index])
                let error = abs(numeric-analytic) / max(1, abs(numeric), abs(analytic))
                guard plus.mask == baseline.mask, minus.mask == baseline.mask,
                      error.isFinite, error <= 1e-4 else {
                    Issue.record("seed=\(seed) B=\(rows) layer=\(l) bias=\(bias) index=\(index) theta=\(theta) h=\(h) L+=\(plus.loss) L-=\(minus.loss) ga=\(analytic) gn=\(numeric) E=\(error)")
                    return
                }
                worst = max(worst, error)
                count += 1
                // 每层分别抽取权重、偏置坐标，用生产 Float 路径交叉检查三个步长。
                if index == 0 {
                    func production(_ value: Float) throws -> Float {
                        var parameters = params
                        var data = Array(tensor.values)
                        data[index] = value
                        let t = try Tensor(shape: tensor.shape, values: data)
                        parameters[l] = LayerParameters(weight: bias ? params[l].weight : t,
                                                        bias: bias ? t : params[l].bias)
                        let network = try NeuralNetwork(config: spec, parameters: parameters)
                        let z = try network.predict(batch.features)
                        return try LossFunction(task: task).value(output: z, targets: targets)
                            + network.regularizationLoss(lambda)
                    }
                    for step: Float in [1/512, 1/256, 1/128] {
                        let p = Float(theta) + step
                        let m = Float(theta) - step
                        let estimate = try (production(p) - production(m)) / (p-m)
                        let diff = abs(Double(estimate)-analytic) / max(1, abs(analytic), abs(Double(estimate)))
                        #expect(diff.isFinite && diff < 5e-4)
                        floatWorst = max(floatWorst, diff)
                    }
                }
            }
        }
    }
    #expect(count == params.reduce(0) { $0 + $1.weight.values.count + $1.bias.values.count })
    print("gradient \(task) \(functions) lambda=\(lambda) B=\(rows) count=\(count) errorMax=\(worst) floatMax=\(floatWorst)")
}

@Test(arguments: [Activation.relu, .sigmoid, .tanh])
func gradientMatrix(_ activation: Activation) throws {
    for task in [LearningTask.sine, .binaryPoints, .mnist] {
        for l2: Float in [0,0.1] {
            try check(task, [activation], l2, rows: 3, width: 4, seed: 42)
        }
    }
}

@Test func deepGradients() throws {
    try check(.binaryPoints, [.tanh,.sigmoid], 0, rows: 1, width: 16, seed: 93)
    try check(.sine, [.relu,.tanh,.sigmoid], 0.1, rows: 2, width: 4, seed: 71)
}

// 原 20 组保持不变。无 L2，确保被检查的梯度来自真实数据项。
@Test func denseTenClassGradient() throws {
    let spec = try config(.mnist, [.tanh], width: 4)
    var rng = RandomStream(2027)
    let network = try NeuralNetwork(config: spec, random: &rng)
    let inputs: [[Float]] = (0..<10).map { _ in
        (0..<784).map { _ in 0.01 + 0.25 * rng.unit() }
    }
    let labels = Array(0..<10)
    let batch = try Batch(features: matrix(10, 784, inputs.flatMap { $0 }), targets: .classes(labels))
    let result = try network.lossAndGradients(batch, l2: 0)
    var ref = Reference(weights: network.parameters.map { $0.weight.values.map(Double.init) },
                        biases: network.parameters.map { $0.bias.values.map(Double.init) },
                        functions: [.tanh, .linear], inputs: inputs.map { $0.map(Double.init) },
                        targets: labels.map(Double.init), task: .mnist, lambda: 0)
    for column in [0, 181, 392, 617, 783] {
        for unit in 0..<4 {
            let i = column * 4 + unit
            let analytic = Double(result.gradients[0].weight.values[i])
            let w = ref.weights[0][i]
            let h = 1e-5
            ref.weights[0][i] = w + h
            let plus = ref.evaluate().loss
            ref.weights[0][i] = w - h
            let minus = ref.evaluate().loss
            ref.weights[0][i] = w
            let numeric = (plus - minus) / (2 * h)
            #expect(abs(numeric) > 1e-8)
            #expect(abs(analytic - numeric) < 1e-6)
        }
    }
}
