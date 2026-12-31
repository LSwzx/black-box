import Foundation

public enum LearningTask: String, Codable, Sendable {
    case binaryPoints, mnist, sine
    var inputs: Int {
        switch self {
        case .binaryPoints: 2
        case .mnist: 784
        case .sine: 1
        }
    }
    var outputs: Int { self == .mnist ? 10 : 1 }
}

public enum Targets: Sendable {
    case classes([Int])
    case regression(Tensor)

    func validate(task: LearningTask, count: Int) throws {
        switch self {
        case .classes(let labels) where task != .sine:
            let n = task == .mnist ? 10 : 2
            guard labels.count == count && labels.allSatisfy({ (0..<n).contains($0) })
            else { throw EngineError.invalid("labels") }
        case .regression(let y) where task == .sine && y.shape == .matrix(rows: count, columns: 1):
            break
        default: throw EngineError.invalid("targets")
        }
    }
}

enum LossFunction {
    case mse, binaryLogits, multiclassLogits

    init(task: LearningTask) {
        switch task {
        case .sine: self = .mse
        case .binaryPoints: self = .binaryLogits
        case .mnist: self = .multiclassLogits
        }
    }

    func value(output: Tensor, targets: Targets) throws -> Float {
        try evaluate(output, targets, gradient: false).loss
    }

    func valueAndGradient(output: Tensor, targets: Targets) throws -> (dataLoss: Float, gradient: Tensor) {
        let result = try evaluate(output, targets, gradient: true)
        return (result.loss, try Tensor(shape: output.shape, values: result.derivatives))
    }

    private func evaluate(_ output: Tensor, _ targets: Targets, gradient: Bool) throws
        -> (loss: Float, derivatives: [Float]) {
        let (rows, cols) = try output.dimensions()
        let task: LearningTask = self == .mse ? .sine : (self == .binaryLogits ? .binaryPoints : .mnist)
        guard cols == task.outputs else { throw EngineError.invalid("outputWidth") }
        try targets.validate(task: task, count: rows)
        var loss: Float = 0
        let x = output.values
        let scale = 1 / Float(rows)
        var g = [Float](repeating: 0, count: gradient ? x.count : 0)
        switch (self, targets) {
        case (.mse, .regression(let y)):
            for i in x.indices {
                let d = x[i] - y.values[i]
                loss += d * d
                if gradient { g[i] = 2 * d * scale }
            }
        case (.binaryLogits, .classes(let labels)):
            for i in x.indices {
                let y = Float(labels[i])
                loss += max(x[i], 0) - y * x[i] + log1p(exp(-abs(x[i])))
                if gradient { g[i] = (sigmoid(x[i]) - y) * scale }
            }
        case (.multiclassLogits, .classes(let labels)):
            for i in 0..<rows {
                let start = i * cols
                let range = start..<(start + cols)
                var peak = x[start]
                for j in range { peak = max(peak, x[j]) }
                var sum: Float = 0
                for j in range {
                    let e = exp(x[j] - peak)
                    sum += e
                    if gradient { g[j] = e }
                }
                let target = start + labels[i]
                // 直接对移位后的分数计算交叉熵，避免先取概率再取对数。
                loss += log(sum) - (x[target] - peak)
                if gradient {
                    for j in range { g[j] = (g[j] / sum - (j == target ? 1 : 0)) * scale }
                }
            }
        default: throw EngineError.invalid("targets")
        }
        return (try finite(loss * scale, "loss"), g)
    }
}
