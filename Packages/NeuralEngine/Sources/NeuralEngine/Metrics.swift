public enum TaskMetrics: Sendable, Codable, Equatable {
    case classification(accuracy: Float, confusion: [[Int]])
    case regression(mae: Float)
}
public struct SplitMetrics: Sendable, Codable, Equatable {
    public let count: Int
    public let dataLoss: Float
    public let taskMetrics: TaskMetrics
}
public struct TrainingMetrics: Sendable, Codable, Equatable {
    public let epoch: Int
    public let step: UInt64
    public let training: SplitMetrics
    public let validation: SplitMetrics
    public let regularizationLoss: Float
}

struct Metrics {
    let task: LearningTask
    private(set) var count = 0
    private var lossSum: Float = 0
    private var absoluteSum: Float = 0
    private var correct = 0
    private var confusion: [[Int]]

    init(_ task: LearningTask) {
        self.task = task
        let n = task == .binaryPoints ? 2 : (task == .mnist ? 10 : 0)
        confusion = Array(repeating: Array(repeating: 0, count: n), count: n)
    }

    mutating func accumulate(output: Tensor, targets: Targets) throws {
        let (rows, cols) = try output.dimensions()
        let mean = try LossFunction(task: task).value(output: output, targets: targets)
        lossSum = try finite(lossSum + mean * Float(rows), "metrics")
        count += rows
        switch targets {
        case .regression(let y):
            for i in 0..<rows { absoluteSum += abs(output.values[i] - y.values[i]) }
            try finite(absoluteSum, "mae")
        case .classes(let y):
            for i in 0..<rows {
                var prediction = 0
                if cols == 1 {
                    prediction = output.values[i] >= 0 ? 1 : 0
                } else {
                    for j in 1..<cols where output.values[i*cols+j] > output.values[i*cols+prediction] {
                        prediction = j
                    }
                }
                confusion[y[i]][prediction] += 1
                if prediction == y[i] { correct += 1 }
            }
        }
    }

    func finish() throws -> SplitMetrics {
        guard count > 0 else { throw EngineError.invalid("emptyMetrics") }
        let n = Float(count)
        let metrics: TaskMetrics = task == .sine
            ? .regression(mae: absoluteSum / n)
            : .classification(accuracy: Float(correct) / n, confusion: confusion)
        return SplitMetrics(count: count, dataLoss: lossSum / n, taskMetrics: metrics)
    }
}
