struct Batch {
    let features: Tensor
    let targets: Targets
}

struct LayerGradient {
    let weight: Tensor
    let bias: Tensor
}

struct BatchResult {
    let dataLoss: Float
    let regularizationLoss: Float
    let gradients: [LayerGradient]
}

extension Layer {
    func backward(input: Tensor, delta: Tensor) throws -> (gradient: LayerGradient, inputGradient: Tensor) {
        // 损失梯度已按实际批大小平均。偏置只沿样本轴求和。
        let gradient = try LayerGradient(weight: input.transposed().matmul(delta), bias: delta.sumRows())
        return (gradient, try delta.matmul(parameters.weight.transposed()))
    }
}

extension NeuralNetwork {
    func regularizationLoss(_ l2: Float) throws -> Float {
        guard l2.isFinite && l2 >= 0 else { throw EngineError.invalid("l2") }
        if l2 == 0 { return 0 }
        var sum: Float = 0
        for layer in layers {
            for w in layer.parameters.weight.values { sum += w * w }
        }
        return try finite(l2 * 0.5 * sum, "regularization")
    }

    func lossAndGradients(_ batch: Batch, l2: Float) throws -> BatchResult {
        let penalty = try regularizationLoss(l2)
        let trace = try forwardForTraining(batch.features)
        let loss = try LossFunction(task: config.task).valueAndGradient(
            output: trace.activations[layers.count], targets: batch.targets)
        try finite(loss.dataLoss + penalty, "totalLoss")
        var delta = loss.gradient
        var reversed: [LayerGradient] = []
        for i in layers.indices.reversed() {
            let layer = layers[i]
            let result = try atLayer(i, "backward") {
                try layer.backward(input: trace.activations[i], delta: delta)
            }
            let weight = try atLayer(i, "l2") {
                try result.gradient.weight.adding(layer.parameters.weight.scaled(by: l2))
            }
            reversed.append(LayerGradient(weight: weight, bias: result.gradient.bias))
            if i > 0 {
                delta = try layers[i-1].activation.backward(
                    upstream: result.inputGradient, z: trace.preactivations[i-1], output: trace.activations[i])
            }
        }
        return BatchResult(dataLoss: loss.dataLoss, regularizationLoss: penalty, gradients: reversed.reversed())
    }
}
