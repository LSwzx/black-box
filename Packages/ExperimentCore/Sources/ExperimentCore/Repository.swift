import Foundation
import NeuralEngine
import StorageCore

struct Entry {
    var record: ExperimentRecord
    var snapshot: TrainingSnapshot
    let data: Dataset
    var revision: Int
}

struct Repository: Sendable {
    let store: FileStore

    // 包内测试使用事件核对实际读取路径，默认无监听者。
    enum Event: Sendable, Equatable { case summary, snapshot, restore, willSave(UUID, Int) }
    let observe: (@Sendable (Event) -> Void)?

    init(store: FileStore, observe: (@Sendable (Event) -> Void)? = nil) {
        self.store = store
        self.observe = observe
    }

    private struct Summary: Decodable {
        let version: Int
        let id: UUID
        let name: String
        let created: Date
        let status: ExperimentStatus
    }

    func summaries() throws -> [LibraryItem] {
        try store.scan().map { item in
            do {
                if let error = item.issue { throw error }
                observe?(.summary)
                let metadata = try store.metadata(item.id)
                let decoder = JSONDecoder()
                guard try decoder.decode(Header.self, from: metadata.bytes).version == 1
                else { throw ExperimentError.unsupportedVersion }
                let row = try decoder.decode(Summary.self, from: metadata.bytes)
                guard row.id == item.id, try name(row.name) == row.name
                else { throw ExperimentError.inconsistentRecord }
                return LibraryItem(id: item.id, revision: metadata.revision, name: row.name,
                                   created: row.created, status: row.status, issue: nil)
            } catch {
                return LibraryItem(id: item.id, revision: item.revision, name: nil, created: nil,
                                   status: nil, issue: LibraryIssue(error))
            }
        }.sorted {
            if $0.created == $1.created { return $0.id.uuidString < $1.id.uuidString }
            return ($0.created ?? .distantPast) > ($1.created ?? .distantPast)
        }
    }

    func name(_ value: String) throws -> String {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 100 else { throw ExperimentError.invalidName }
        return text
    }

    func initial(_ config: ExperimentConfig, name: String, source: UUID? = nil,
                 id: UUID = UUID(), created: Date = Date()) throws -> Entry {
        guard config.dataset.task == config.training.network.task else { throw ExperimentError.wrongTask }
        let data = try config.dataset.load()
        let trainer = try Trainer(config: config.training, dataset: data)
        let snapshot = trainer.trainingSnapshot()
        var counts: [Int] = []
        if case .classes(let labels) = data.targets {
            counts = Array(repeating: 0, count: config.dataset == .mnist ? 10 : 2)
            let selected = Set(trainer.partitions.training)
            for (i,id) in data.ids.enumerated() where selected.contains(id) { counts[labels[i]] += 1 }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(snapshot.model.parameters)
        var fingerprint: UInt64 = 14695981039346656037
        for byte in bytes { fingerprint = (fingerprint ^ UInt64(byte)) &* 1099511628211 }
        let record = ExperimentRecord(version: 1, id: id, sourceID: source,
            name: try self.name(name), created: created, config: config, loss: config.dataset.task.lossName,
            dataset: data.identity, environment: .current, initialFingerprint: String(fingerprint, radix: 16),
            classCounts: counts, status: .ready, seconds: 0, history: [], cursor: trainer.cursor)
        return Entry(record: record, snapshot: snapshot, data: data, revision: 0)
    }

    private func check(_ record: ExperimentRecord, _ snapshot: TrainingSnapshot, id: UUID, data: Dataset) throws {
        guard snapshot.model.version == 1, record.environment.engineVersion == RuntimeInfo.current.engineVersion
        else { throw ExperimentError.unsupportedVersion }
        guard record.config.dataset.rawValue == record.dataset.name, record.dataset == data.identity
        else { throw ExperimentError.incompatibleData }
        let verifiedCounts = try snapshot.validateStructure(dataset: data)
        guard record.classCounts == verifiedCounts else { throw ExperimentError.inconsistentRecord }
        guard record.version == 1, snapshot.version == 1 else { throw ExperimentError.unsupportedVersion }
        if let failure = record.failure {
            guard record.status == .failed, failure.epoch == record.cursor.epoch,
                  failure.batchOffset == record.cursor.nextOffset else { throw ExperimentError.inconsistentRecord }
        }
        guard record.id == id, record.dataset == snapshot.dataset, record.config.training == snapshot.config,
              record.config.dataset.task == snapshot.config.network.task,
              record.loss == record.config.dataset.task.lossName, record.cursor == snapshot.cursor,
              record.history == snapshot.history, record.seconds.isFinite, record.seconds >= 0,
              (record.status == .completed) == (snapshot.cursor.phase == .completed),
              record.status != .ready || snapshot.cursor.step == 0,
              record.status != .interrupted, try name(record.name) == record.name
        else { throw ExperimentError.inconsistentRecord }
    }

    func save(_ entry: inout Entry) throws {
        let id = entry.record.id
        try check(entry.record, entry.snapshot, id: id, data: entry.data)
        // 异环境可读取通过结构校验的记录。若要轮换已有备份，必须还能
        // 在本机验证预处理和零步初值。首次导入没有旧代可覆盖。
        if entry.revision > 0 && entry.record.environment != .current {
            do { _ = try Trainer(restoring: entry.snapshot, dataset: entry.data) }
            catch { throw ExperimentError.incompatibleEnvironment }
        }
        let json = JSONEncoder()
        json.outputFormatting = [.sortedKeys, .prettyPrinted]
        let binary = PropertyListEncoder()
        binary.outputFormat = .binary
        let metadata = try json.encode(entry.record)
        let bytes = try binary.encode(entry.snapshot)
        guard try PropertyListDecoder().decode(TrainingSnapshot.self, from: bytes) == entry.snapshot,
              try JSONDecoder().decode(ExperimentRecord.self, from: metadata) == entry.record
        else { throw ExperimentError.inconsistentRecord }
        observe?(.willSave(id, entry.revision))
        entry.revision = try store.save(id, metadata: metadata, snapshot: bytes, expectedRevision: entry.revision)
    }

    private struct Header: Decodable { let version: Int }

    func load(_ id: UUID, previous: Bool = false) throws -> Entry {
        try validated(id, previous: previous).entry
    }

    func validated(_ id: UUID, previous: Bool = false) throws -> (entry: Entry, trainer: Trainer?) {
        observe?(.snapshot)
        let files = try store.load(id, previous: previous)
        // 先读取版本头，未知格式即使缺少旧字段也不能当成可清理的损坏项。
        struct StateHeader: Decodable {
            let model: Header
            let random: Header
        }
        guard try JSONDecoder().decode(Header.self, from: files.metadata).version == 1,
              try PropertyListDecoder().decode(Header.self, from: files.snapshot).version == 1
        else { throw ExperimentError.unsupportedVersion }
        let header = try PropertyListDecoder().decode(StateHeader.self, from: files.snapshot)
        guard header.model.version == 1, header.random.version == 1
        else { throw ExperimentError.unsupportedVersion }
        let record = try JSONDecoder().decode(ExperimentRecord.self, from: files.metadata)
        let snapshot = try PropertyListDecoder().decode(TrainingSnapshot.self, from: files.snapshot)
        let data = try record.config.dataset.load()
        try check(record, snapshot, id: id, data: data)
        let entry = Entry(record: record, snapshot: snapshot, data: data, revision: files.revision)
        guard record.environment == .current else { return (entry, nil) }
        observe?(.restore)
        return (entry, try Trainer(restoring: snapshot, dataset: data))
    }
}
