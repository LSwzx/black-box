import Foundation
import NeuralEngine
import StorageCore

/// 每个存储目录由一个管理器拥有。每次只推进一个小实验。
public actor ExperimentManager {
    private let repository: Repository
    private struct Session {
        let token: UUID
        var entry: Entry
        var trainer: Trainer
    }
    private var hub = EventHub()
    private var active: Session?
    private var worker: Task<Void, Error>?
    // 同长度损坏及内部版本异常只有完整校验才能确定。按代号记住已发现的异常。
    private var issues: [UUID: (revision: Int, issue: LibraryIssue)] = [:]
    // 仅供 wait 传播最近一次任务错误。可执行操作以最后一次持久化状态为准。
    private var failures: [UUID: any Error] = [:]

    public init(root: URL) throws {
        repository = Repository(store: try FileStore(root: root))
    }

    init(repository: Repository) {
        self.repository = repository
    }

    public func create(name: String, config: ExperimentConfig) throws -> UUID {
        var entry = try repository.initial(config, name: name)
        try repository.save(&entry)
        return entry.record.id
    }

    /// 显式导入真实完成的示例。相同 ID 已存在时保留用户的重命名。
    public func importCompletedDemo() throws -> UUID {
        guard let root = Bundle.module.url(forResource: "Demo", withExtension: nil, subdirectory: "Samples")
        else { throw ExperimentError.missingResource }
        let source = try Repository(store: FileStore(root: root))
        let ids = try source.store.list()
        guard ids.count == 1, let id = ids.first else { throw ExperimentError.inconsistentRecord }
        var sample = try source.load(id)
        guard sample.record.status == .completed, sample.record.config.dataset == .noisyPoints
        else { throw ExperimentError.incomplete }
        if try repository.store.list().contains(id) {
            _ = try repository.load(id)
        } else {
            sample.revision = 0
            try repository.save(&sample)
        }
        return id
    }

    public func detail(_ id: UUID) throws -> ExperimentRecord {
        if let session = active, session.entry.record.id == id {
            var result = session.entry.record
            result.cursor = session.trainer.cursor
            result.history = session.trainer.history
            return result
        }
        var record: ExperimentRecord
        do {
            record = try repository.load(id).record
            issues[id] = nil
        } catch {
            if let revision = try? repository.store.latestRevision(id) {
                issues[id] = (revision, LibraryIssue(error))
            }
            throw error
        }
        if record.status == .running { record.status = .interrupted }
        return record
    }

    /// 文件枚举和摘要解码不占用训练 actor，各条目独立锁定。
    public func list() async throws -> [LibraryItem] {
        let startedWith = active?.entry.record.id
        var rows = try await Task.detached(priority: .utility) { [repository] in
            try repository.summaries()
        }.value
        for i in rows.indices where rows[i].issue == nil {
            let id = rows[i].id
            if let known = issues[id], known.revision == rows[i].revision {
                rows[i] = LibraryItem(id: id, revision: known.revision, name: nil,
                                      created: nil, status: nil, issue: known.issue)
            } else if rows[i].status == .running && active?.entry.record.id != id &&
                        (startedWith != id || failures[id] != nil) {
                rows[i].status = .interrupted
            }
        }
        return rows
    }

    public func quarantineDamaged(_ id: UUID, expectedRevision: Int, confirmed: Bool) throws {
        guard confirmed else { throw ExperimentError.confirmationRequired }
        guard active?.entry.record.id != id else { throw ExperimentError.busy }
        guard try repository.store.latestRevision(id) == expectedRevision
        else { throw StorageError.conflict }
        do {
            _ = try repository.load(id)
        } catch {
            guard LibraryIssue(error) == .damaged else { throw error }
            try repository.store.quarantine(id, expectedRevision: expectedRevision)
            hub.finish(id)
            issues[id] = nil
            failures[id] = nil
            return
        }
        throw ExperimentError.notDamaged
    }

    /// 即使有损坏条目也能列出其余实验，并向调用方返回逐项错误。
    public func inventory() throws -> [UUID: Result<ExperimentRecord, any Error>] {
        var result: [UUID: Result<ExperimentRecord, any Error>] = [:]
        for item in try repository.store.scan() {
            result[item.id] = Result {
                if let issue = item.issue { throw issue }
                return try detail(item.id)
            }
        }
        return result
    }

    /// 固定在请求时的已提交批次。后续分析不需要持有管理器的隔离域。
    public func inspect(_ id: UUID) throws -> ModelInspection {
        if let session = active, session.entry.record.id == id {
            return ModelInspection(model: session.trainer.modelSnapshot(),
                                   data: session.entry.data, cursor: session.trainer.cursor,
                                   sampleIDs: session.trainer.partitions.training)
        }
        return try inspection(repository.load(id))
    }

    public func history(_ id: UUID) throws -> EpochHistory {
        try EpochHistory(detail(id))
    }

    /// 只列当前和上一代仍有参数的真实轮末，不能从曲线反推历史模型。
    public func availableModelEpochs(_ id: UUID) throws -> [Int] {
        let latest = try repository.load(id)
        var epochs = Set<Int>()
        if let epoch = latest.exactEpoch { epochs.insert(epoch) }
        do {
            let prior = try repository.load(id, previous: true)
            if prior.record.config == latest.record.config, let epoch = prior.exactEpoch {
                epochs.insert(epoch)
            }
        } catch StorageError.missing { /* 仅有一代 */ }
        return epochs.sorted()
    }

    public func inspect(_ id: UUID, savedEpoch: Int) throws -> ModelInspection {
        let latest = try repository.load(id)
        guard savedEpoch > 0, savedEpoch <= latest.record.history.count else { throw ExperimentError.missingEpoch }
        if latest.exactEpoch == savedEpoch { return inspection(latest) }
        do {
            let prior = try repository.load(id, previous: true)
            if prior.record.config == latest.record.config, prior.exactEpoch == savedEpoch {
                return inspection(prior)
            }
        } catch StorageError.missing { /* 该轮无模型 */ }
        throw ExperimentError.modelUnavailable
    }

    private func inspection(_ entry: Entry) -> ModelInspection {
        ModelInspection(model: entry.snapshot.model, data: entry.data, cursor: entry.snapshot.cursor,
                        sampleIDs: entry.snapshot.partitions.training)
    }

    /// 只有尚未启动的配置可原位编辑。沿用 ID、创建时间、来源及版本冲突保护。
    public func update(_ id: UUID, config: ExperimentConfig) throws {
        guard active?.entry.record.id != id else { throw ExperimentError.busy }
        let old = try repository.load(id)
        guard old.record.status == .ready else { throw ExperimentError.invalidTransition }
        guard old.record.canStart else { throw ExperimentError.incompatibleEnvironment }
        var entry = try repository.initial(config, name: old.record.name, source: old.record.sourceID,
                                           id: id, created: old.record.created)
        entry.revision = old.revision
        try repository.save(&entry)
    }

    public func createVariant(of id: UUID, name: String, config: ExperimentConfig) throws -> UUID {
        let source = try detail(id)
        guard source.status == .completed else { throw ExperimentError.incomplete }
        var copy = try repository.initial(config, name: name, source: id)
        try repository.save(&copy)
        return copy.record.id
    }

    public func savedSnapshot(_ id: UUID) throws -> TrainingSnapshot {
        try repository.load(id).snapshot
    }

    public func rename(_ id: UUID, to name: String) throws {
        guard active?.entry.record.id != id else { throw ExperimentError.busy }
        var entry = try repository.load(id)
        entry.record.name = try repository.name(name)
        try repository.save(&entry)
    }

    public func delete(_ id: UUID) throws {
        guard active?.entry.record.id != id else { throw ExperimentError.busy }
        let stored = try repository.load(id)
        try repository.store.delete(id, expectedRevision: stored.revision)
        hub.finish(id)
        issues[id] = nil
        failures[id] = nil
    }

    /// 先注册再启动。暂停时保留订阅，终止后以持久化详情为准。
    public func events(for id: UUID) throws -> AsyncStream<ExperimentEvent> {
        let record = try detail(id)
        guard record.continuation != .restartOnly else { throw ExperimentError.incompatibleEnvironment }
        guard [.ready, .paused, .running, .interrupted].contains(record.status)
        else { throw ExperimentError.invalidTransition }
        let token = UUID()
        return hub.subscribe(id, token: token) { [weak self] in
            Task { await self?.unsubscribe(id, token: token) }
        }
    }

    private func unsubscribe(_ id: UUID, token: UUID) {
        hub.remove(id, token: token)
    }

    public func start(_ id: UUID) throws {
        try launch(id, continuing: false)
    }

    public func resume(_ id: UUID) throws {
        try launch(id, continuing: true)
    }

    /// 仅供交互观察。轮末提交后让出执行权，原有调用始终全速运行。
    public func start(_ id: UUID, paced: Bool) throws {
        try launch(id, continuing: false, paced: paced)
    }

    public func resume(_ id: UUID, paced: Bool) throws {
        try launch(id, continuing: true, paced: paced)
    }

    private func launch(_ id: UUID, continuing: Bool, paced: Bool = false) throws {
        guard active == nil else { throw ExperimentError.busy }
        let result = try repository.validated(id)
        var entry = result.entry
        let state = entry.record.status
        guard continuing ? (state == .paused || state == .running) : state == .ready
        else { throw ExperimentError.invalidTransition }
        guard let trainer = result.trainer else { throw ExperimentError.incompatibleEnvironment }
        entry.record.status = .running
        try repository.save(&entry)
        failures[id] = nil
        let token = UUID()
        active = Session(token: token, entry: entry, trainer: trainer)
        hub.publish(continuing ? .trainingResumed : .trainingStarted, entry: entry, cursor: trainer.cursor)
        if !continuing { hub.publish(.epochStarted, entry: entry, cursor: trainer.cursor) }
        worker = Task { [weak self] in
            while let self, let delay = try await self.nextDelay(token, paced: paced) {
                if delay > .zero { try await Task.sleep(for: delay) }
                else { await Task.yield() }
            }
        }
    }

    private func nextDelay(_ token: UUID, paced: Bool) throws -> Duration? {
        let epoch = active?.trainer.cursor.epoch
        guard try advance(token) else { return nil }
        return paced && active?.trainer.cursor.epoch != epoch ? .milliseconds(350) : .zero
    }

    // 单步不挂起。控制请求只能观察完整的批次或轮末提交点。
    private func advance(_ token: UUID) throws -> Bool {
        guard var session = active, session.token == token else { return false }
        let clock = ContinuousClock()
        let start = clock.now
        // advance 在轮末会切换到下一轮，写入事件需保留实际完成轮的游标。
        let operation = session.trainer.cursor
        let event: TrainingEvent
        do {
            event = try session.trainer.advance()
        } catch {
            session.entry.record.failure = TrainingFailure(error, cursor: operation)
            try workerCheckpoint(&session, status: .failed, operation: operation)
            failures[session.entry.record.id] = error
            hub.publish(.trainingFailed, entry: session.entry, cursor: operation)
            active = nil
            worker = nil
            throw error
        }
        let duration = start.duration(to: clock.now).components
        session.entry.record.seconds += Double(duration.seconds) + Double(duration.attoseconds) / 1e18
        switch event {
        case .evaluationProgress:
            break
        case .batchCommitted(let cursor):
            hub.publish(.batchProgress, entry: session.entry, cursor: cursor)
        case .epochCompleted(let metrics):
            let done = session.trainer.cursor.phase == .completed
            try workerCheckpoint(&session, status: done ? .completed : .running, operation: operation)
            // 非末轮的 Trainer 游标此时已移到下一轮，事件轮号取已提交的指标。
            hub.publish(.epochCompleted, entry: session.entry, cursor: session.trainer.cursor, metrics: metrics)
            if done {
                hub.publish(.trainingCompleted, entry: session.entry, cursor: session.trainer.cursor, metrics: metrics)
                active = nil
                worker = nil
                return false
            }
            hub.publish(.epochStarted, entry: session.entry, cursor: session.trainer.cursor)
        }
        active = session
        return true
    }

    // 后台任务写入失败时，订阅者收到失败操作和上次持久化位置。
    // 主动暂停、取消则由调用方直接接收错误，未持久化时不替换活动会话。
    private func workerCheckpoint(_ session: inout Session, status: ExperimentStatus,
                                  operation: TrainingCursor) throws {
        let durable = session.entry.snapshot.cursor
        do {
            try checkpoint(&session, status: status)
        } catch {
            failures[session.entry.record.id] = error
            hub.publish(.trainingFailed, entry: session.entry, cursor: operation, recoveryCursor: durable)
            active = nil
            worker = nil
            throw error
        }
    }

    private func checkpoint(_ session: inout Session, status: ExperimentStatus) throws {
        session.entry.snapshot = session.trainer.trainingSnapshot()
        session.entry.record.status = status
        session.entry.record.history = session.trainer.history
        session.entry.record.cursor = session.trainer.cursor
        try repository.save(&session.entry)
    }

    public func pause(_ id: UUID) throws {
        guard var session = active, session.entry.record.id == id else { throw ExperimentError.invalidTransition }
        try session.trainer.pause()
        try checkpoint(&session, status: .paused)
        hub.publish(.trainingPaused, entry: session.entry, cursor: session.trainer.cursor)
        active = nil
        worker = nil
    }

    public func cancel(_ id: UUID) throws {
        if var session = active, session.entry.record.id == id {
            try session.trainer.cancel()
            try checkpoint(&session, status: .cancelled)
            hub.publish(.trainingCancelled, entry: session.entry, cursor: session.trainer.cursor)
            active = nil
            worker = nil
        } else {
            var entry = try repository.load(id)
            guard [.ready,.running,.paused].contains(entry.record.status) else { throw ExperimentError.invalidTransition }
            entry.record.status = .cancelled
            try repository.save(&entry)
            hub.publish(.trainingCancelled, entry: entry, cursor: entry.snapshot.cursor)
        }
        failures[id] = nil
    }

    public func wait(_ id: UUID) async throws -> ExperimentRecord {
        if active?.entry.record.id == id, let worker { try await worker.value }
        if let failure = failures[id] { throw failure }
        return try detail(id)
    }

    /// 由用户主动选择。生成新的待启动实验，从第零步开始，不复制历史、动量或游标。
    public func restartFromConfig(_ id: UUID, name: String) throws -> UUID {
        guard active?.entry.record.id != id else { throw ExperimentError.busy }
        let source = try detail(id)
        guard source.continuation != .unavailable else { throw ExperimentError.invalidTransition }
        var fresh = try repository.initial(source.config, name: name, source: id)
        guard fresh.record.dataset == source.dataset else { throw ExperimentError.incompatibleData }
        try repository.save(&fresh)
        return fresh.record.id
    }

    public func reproduce(_ id: UUID, name: String) throws -> UUID {
        guard active == nil else { throw ExperimentError.busy }
        let source = try repository.load(id)
        guard source.record.status == .completed else { throw ExperimentError.incomplete }
        var copy = try repository.initial(source.record.config, name: name, source: id)
        guard copy.record.config == source.record.config,
              copy.record.dataset == source.record.dataset,
              copy.record.initialFingerprint == source.record.initialFingerprint,
              copy.snapshot.partitions == source.snapshot.partitions else { throw ExperimentError.incompatibleData }
        try repository.save(&copy)
        try start(copy.record.id)
        return copy.record.id
    }

    public func compare(_ first: UUID, _ second: UUID) throws -> Comparison {
        let a = try repository.load(first)
        let b = try repository.load(second)
        guard first != second, a.record.status == .completed, b.record.status == .completed
        else { throw ExperimentError.incomplete }
        return Comparison(a.record, b.record, identicalPartitions: a.snapshot.partitions == b.snapshot.partitions)
    }

    /// 损坏的最新代保持不动。上一代通过校验后以独立 ID 保存。
    public func recoverPrevious(_ id: UUID, name: String) throws -> UUID {
        guard active?.entry.record.id != id else { throw ExperimentError.busy }
        let previous = try repository.load(id, previous: true)
        guard previous.record.environment == .current else { throw ExperimentError.incompatibleEnvironment }
        var copy = try repository.initial(previous.record.config, name: name, source: id)
        copy.snapshot = previous.snapshot
        copy.record.status = previous.record.status == .running ? .paused : previous.record.status
        copy.record.cursor = previous.record.cursor
        copy.record.history = previous.record.history
        copy.record.seconds = previous.record.seconds
        copy.record.failure = previous.record.failure
        try repository.save(&copy)
        return copy.record.id
    }
}
