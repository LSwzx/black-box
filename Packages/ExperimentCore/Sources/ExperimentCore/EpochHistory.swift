import NeuralEngine
import ExperimentRecords

public struct EpochHistory: Sendable {
    public let all: [TrainingMetrics]
    public let curve: [Observation]
    public let classification: Bool

    init(_ record: ExperimentRecord) {
        let summary = record.summary
        all = record.history
        curve = summary.curve
        classification = summary.classification
    }

    public func epoch(_ number: Int) throws -> TrainingMetrics {
        guard number > 0, number <= all.count else { throw ExperimentError.missingEpoch }
        return all[number-1]
    }

    public func epochs(in range: ClosedRange<Int>) throws -> [TrainingMetrics] {
        guard range.lowerBound > 0, range.upperBound <= all.count else { throw ExperimentError.missingEpoch }
        return Array(all[(range.lowerBound-1)..<range.upperBound])
    }

    public var loss: [(epoch: Int, training: Float, validation: Float)] {
        curve.map { ($0.epoch, $0.trainingLoss, $0.validationLoss) }
    }

    public var accuracy: [(epoch: Int, training: Float, validation: Float)]? {
        guard classification else { return nil }
        return curve.compactMap {
            guard let train = $0.trainingAccuracy, let valid = $0.validationAccuracy else { return nil }
            return ($0.epoch, train, valid)
        }
    }

    public var confusion: [(epoch: Int, training: [[Int]], validation: [[Int]])]? {
        guard classification else { return nil }
        return all.map { ($0.epoch, $0.training.taskMetrics.matrix, $0.validation.taskMetrics.matrix) }
    }
}

extension Entry {
    /// 仅当参数步号与已完成轮末完全相同才允许回看。
    var exactEpoch: Int? {
        guard let last = snapshot.history.last, last.step == snapshot.cursor.step else { return nil }
        return last.epoch
    }
}
