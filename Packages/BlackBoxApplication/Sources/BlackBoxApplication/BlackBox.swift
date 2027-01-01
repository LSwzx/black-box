import Foundation
import ExperimentCore
import NeuralEngine
import ResearchCore
import StorageCore

/// 单个数据目录共用一个管理器。外部只能取得下列服务和只读结果。
public struct BlackBox: Sendable {
    public let experiments: Experiments
    public let training: Training
    public let analysis: Analysis

    public init(root: URL) throws {
        let manager = try ExperimentManager(root: root)
        experiments = Experiments(manager: manager)
        training = Training(manager: manager)
        analysis = Analysis(manager: manager)
    }
}

// 复用已有值类型。应用不持有 Trainer、Tensor、仓储或模型参数的写入口。
public typealias Preset = BuiltIn
public typealias Configuration = ExperimentConfig
public typealias TrainingOptions = TrainingConfig
public typealias Network = NetworkConfig
public typealias HiddenLayer = HiddenLayerConfig
public typealias Optimizer = OptimizerConfig
public typealias Split = SplitPolicy
public typealias Experiment = ExperimentRecord
public typealias LibraryRow = LibraryItem
public typealias ProgressEvent = ExperimentEvent
public typealias History = EpochHistory
public typealias ExperimentComparison = Comparison
public typealias Report = DiagnosisReport
public typealias Suggestion = Finding
public typealias ExperimentFailure = ExperimentError
public typealias StorageFailure = StorageError
public typealias ComputationFailure = EngineError
public typealias LayerWeights = WeightVisualizationData
public typealias Activations = ActivationSnapshot
public typealias Boundary = DecisionBoundary
