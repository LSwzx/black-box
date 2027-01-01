import Foundation
import NeuralEngine

public struct ExperimentEvent: Sendable, Equatable {
    public enum Kind: Sendable {
        case trainingStarted, epochStarted, batchProgress, epochCompleted
        case trainingPaused, trainingResumed, trainingCancelled, trainingCompleted, trainingFailed
    }

    public let experimentID: UUID
    public let sequence: UInt64
    public let kind: Kind
    public let status: ExperimentStatus
    public let epoch: Int
    public let totalEpochs: Int
    /// 本轮已提交的批次数，尚未开始时为 0。
    public let batch: Int
    public let totalBatches: Int
    public let metrics: TrainingMetrics?
    public let failure: TrainingFailure?
    /// 后台保存失败时的上次成功提交位置。恢复前仍须重新读取并校验磁盘记录。
    public let recoveryCursor: TrainingCursor?
}

/// 仅由 ExperimentManager actor 串行操作，订阅者各有独立的队列。
struct EventHub {
    typealias Stream = AsyncStream<ExperimentEvent>
    private var streams: [UUID: [UUID: Stream.Continuation]] = [:]
    private var sequence: UInt64 = 0
    private var lastProgress: ContinuousClock.Instant?

    mutating func subscribe(_ id: UUID, token: UUID,
                            terminated: @escaping @Sendable () -> Void) -> Stream {
        let (stream, continuation) = Stream.makeStream()
        continuation.onTermination = { _ in terminated() }
        streams[id, default: [:]][token] = continuation
        return stream
    }

    mutating func remove(_ id: UUID, token: UUID) {
        streams[id]?[token] = nil
        if streams[id]?.isEmpty == true { streams[id] = nil }
    }

    mutating func finish(_ id: UUID) {
        guard let observers = streams.removeValue(forKey: id) else { return }
        for observer in observers.values { observer.finish() }
    }

    mutating func publish(_ kind: ExperimentEvent.Kind, entry: Entry, cursor: TrainingCursor,
                          metrics: TrainingMetrics? = nil, recoveryCursor: TrainingCursor? = nil) {
        let id = entry.record.id
        guard let observers = streams[id] else { return }
        let config = entry.record.config.training
        let total = 1 + (entry.snapshot.partitions.training.count - 1) / config.batchSize
        let batch = metrics != nil ? total :
            (cursor.nextOffset == 0 ? 0 : 1 + (cursor.nextOffset - 1) / config.batchSize)
        if kind == .epochStarted || kind == .trainingResumed { lastProgress = nil }
        if kind == .batchProgress && batch != total {
            // 最多七个中途进度点，另发末批。短轮次不连续刷新。
            let stride = 1 + (total - 1) / 8
            guard batch % stride == 0 else { return }
            let now = ContinuousClock.now
            if let lastProgress, lastProgress.duration(to: now) < .milliseconds(100) { return }
            lastProgress = now
        }
        sequence += 1
        let event = ExperimentEvent(experimentID: id, sequence: sequence, kind: kind,
            status: recoveryCursor == nil ? entry.record.status : .interrupted,
            epoch: metrics?.epoch ?? cursor.epoch, totalEpochs: config.epochs,
            batch: batch, totalBatches: total, metrics: metrics,
            failure: recoveryCursor == nil ? entry.record.failure : TrainingFailure(checkpoint: cursor),
            recoveryCursor: recoveryCursor)
        for observer in observers.values { observer.yield(event) }
        switch kind {
        case .trainingCompleted, .trainingCancelled, .trainingFailed: finish(id)
        default: break
        }
    }
}
