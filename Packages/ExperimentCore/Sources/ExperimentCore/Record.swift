import Foundation
import StorageCore
import NeuralEngine
import ExperimentRecords

public enum LibraryIssue: Sendable, Equatable {
    case damaged, unsupported, notDirectory, unavailable

    init(_ error: any Error) {
        switch error {
        case StorageError.invalidRoot: self = .notDirectory
        case StorageError.unsupported, ExperimentError.unsupportedVersion: self = .unsupported
        case StorageError.corrupt, is DecodingError, is EngineError, ExperimentError.inconsistentRecord:
            self = .damaged
        default: self = .unavailable
        }
    }
}

/// 仅作列表展示，完整性以 detail 的校验结果为准。异常项仅暴露 ID、代号和原因。
public struct LibraryItem: Sendable {
    public let id: UUID
    public let revision: Int?
    public let name: String?
    public let created: Date?
    public internal(set) var status: ExperimentStatus?
    public let issue: LibraryIssue?
}

public enum ExperimentStatus: String, Codable, Sendable {
    case ready, running, paused, interrupted, cancelled, completed, failed
}

public struct RuntimeInfo: Codable, Sendable, Equatable {
    public let system: String
    public let architecture: String
    public let mode: String
    public let engineVersion: Int
    public let compilerFamily: String

    public static var current: RuntimeInfo {
        #if arch(x86_64)
        let architecture = "x86_64"
        #elseif arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "other"
        #endif
        #if DEBUG
        let mode = "debug"
        #else
        let mode = "release"
        #endif
        #if compiler(>=6.5)
        let compiler = "6.5+"
        #elseif compiler(>=6.4)
        let compiler = "6.4"
        #else
        let compiler = "6.0-6.3"
        #endif
        return RuntimeInfo(system: ProcessInfo.processInfo.operatingSystemVersionString,
                           architecture: architecture, mode: mode, engineVersion: 1, compilerFamily: compiler)
    }
}

extension LearningTask {
    var lossName: String {
        switch self {
        case .binaryPoints: "binaryLogits"
        case .sine: "mse"
        case .mnist: "multiclassLogits"
        }
    }
}

extension OptimizerConfig {
    var rate: Float {
        switch self {
        case .sgd(let rate), .adam(let rate,_,_,_): rate
        }
    }
}

extension TaskMetrics {
    var accuracy: Float? {
        if case .classification(let value,_) = self { return value }
        return nil
    }
    var matrix: [[Int]] {
        if case .classification(_,let values) = self { return values }
        return []
    }
}

/// 仅保存约定的结构化值，不保存异常描述、输入数据或文件路径。
public struct TrainingFailure: Codable, Equatable, Sendable {
    public enum Code: String, Codable, Sendable { case numericalFailure, engineFailure, checkpointFailure }
    public enum Operation: String, Codable, Sendable {
        case sgd, adam, forward, backward, l2, predict, training, evaluating, checkpoint
    }
    public let code: Code
    public let operation: Operation
    public let epoch: Int
    public let batchOffset: Int

    /// 仅随事件返回。写入失败时不能声称此原因已持久化。
    init(checkpoint cursor: TrainingCursor) {
        code = .checkpointFailure
        operation = .checkpoint
        epoch = cursor.epoch
        batchOffset = cursor.nextOffset
    }

    init(_ fault: any Error, cursor: TrainingCursor) {
        epoch = cursor.epoch
        batchOffset = cursor.nextOffset
        let phase: Operation = cursor.phase == .evaluating ? .evaluating : .training
        if let engine = fault as? EngineError, case .numericalFailure(_, _, _, let operation) = engine {
            code = .numericalFailure
            let name = String(operation.prefix { $0 != "." })
            self.operation = Operation(rawValue: name) ?? phase
        } else {
            code = .engineFailure
            operation = phase
        }
    }
}

public struct ExperimentRecord: Codable, Sendable, Equatable {
    public let version: Int
    public let id: UUID
    public let sourceID: UUID?
    public internal(set) var name: String
    public let created: Date
    public let config: ExperimentConfig
    public let loss: String
    public let dataset: DatasetIdentity
    public let environment: RuntimeInfo
    public let initialFingerprint: String
    public let classCounts: [Int]
    public internal(set) var status: ExperimentStatus
    public internal(set) var seconds: Double
    public internal(set) var history: [TrainingMetrics]
    public internal(set) var cursor: TrainingCursor
    public internal(set) var failure: TrainingFailure? = nil
    /// 详情中明确区分同环境精确续训和跨环境从头新建。
    public enum Continuation: Sendable { case resumeExactly, restartOnly, unavailable }
    public var canStart: Bool { status == .ready && environment == .current }

    public var continuation: Continuation {
        if status == .ready && !canStart { return .restartOnly }
        guard status == .paused || status == .interrupted else { return .unavailable }
        return environment == .current ? .resumeExactly : .restartOnly
    }

    public var finalMetrics: TrainingMetrics? { history.last }

    public var summary: ExperimentSummary {
        let curve = history.map {
            Observation(epoch: $0.epoch, trainingLoss: $0.training.dataLoss,
                        validationLoss: $0.validation.dataLoss,
                        trainingAccuracy: $0.training.taskMetrics.accuracy,
                        validationAccuracy: $0.validation.taskMetrics.accuracy)
        }
        return ExperimentSummary(id: id.uuidString, completed: status == .completed,
                                 classification: config.dataset.task != .sine,
                                 learningRate: config.training.optimizer.rate, curve: curve,
                                 classCounts: classCounts,
                                 confusion: finalMetrics?.validation.taskMetrics.matrix ?? [])
    }
}

public enum Difference: String, Sendable {
    case dataset, split, network, loss, optimizer, optimizerParameters, learningRate
    case batchSize, epochs, l2, seed, environment
}

public struct Comparison: Sendable {
    public let first: ExperimentRecord
    public let second: ExperimentRecord
    public let differences: [Difference]
    public let sameEvaluation: Bool

    init(_ a: ExperimentRecord, _ b: ExperimentRecord, identicalPartitions: Bool) {
        first = a
        second = b
        let x = a.config.training, y = b.config.training
        var changes: [Difference] = []
        if a.dataset != b.dataset { changes.append(.dataset) }
        if !identicalPartitions { changes.append(.split) }
        if x.network != y.network { changes.append(.network) }
        if a.loss != b.loss { changes.append(.loss) }
        switch (x.optimizer, y.optimizer) {
        case (.sgd, .sgd): break
        case let (.adam(_, b1, b2, eps), .adam(_, c1, c2, other)):
            if b1 != c1 || b2 != c2 || eps != other { changes.append(.optimizerParameters) }
        default: changes.append(.optimizer)
        }
        if x.optimizer.rate != y.optimizer.rate { changes.append(.learningRate) }
        if x.batchSize != y.batchSize { changes.append(.batchSize) }
        if x.epochs != y.epochs { changes.append(.epochs) }
        if x.l2 != y.l2 { changes.append(.l2) }
        if x.seed != y.seed { changes.append(.seed) }
        if a.environment != b.environment { changes.append(.environment) }
        differences = changes
        sameEvaluation = a.dataset == b.dataset && a.loss == b.loss && identicalPartitions
    }

    public var validationLossChange: Float? {
        guard sameEvaluation, let a = first.finalMetrics, let b = second.finalMetrics else { return nil }
        return b.validation.dataLoss - a.validation.dataLoss
    }
}
