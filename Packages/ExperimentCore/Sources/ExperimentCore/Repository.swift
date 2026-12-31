import Foundation
import NeuralEngine
import StorageCore

struct Entry {
    var record: ExperimentRecord
    var snapshot: TrainingSnapshot
    var revision: Int
}

struct Repository: Sendable {
    let store: FileStore

    func name(_ value: String) throws -> String {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 100 else { throw ExperimentError.invalidName }
        return text
    }

    func initial(_ config: ExperimentConfig, name: String, source: UUID? = nil) throws -> Entry {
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
        let record = ExperimentRecord(version: 1, id: UUID(), sourceID: source,
            name: try self.name(name), created: Date(), config: config, loss: config.dataset.task.lossName,
            dataset: data.identity, environment: .current, initialFingerprint: String(fingerprint, radix: 16),
            classCounts: counts, status: .ready, seconds: 0, history: [], cursor: trainer.cursor)
        return Entry(record: record, snapshot: snapshot, revision: 0)
    }

    private func check(_ record: ExperimentRecord, _ snapshot: TrainingSnapshot, id: UUID) throws {
        guard record.version == 1, snapshot.version == 1 else { throw ExperimentError.unsupportedVersion }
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
        try check(entry.record, entry.snapshot, id: id)
        let json = JSONEncoder()
        json.outputFormatting = [.sortedKeys, .prettyPrinted]
        let binary = PropertyListEncoder()
        binary.outputFormat = .binary
        let metadata = try json.encode(entry.record)
        let bytes = try binary.encode(entry.snapshot)
        guard try PropertyListDecoder().decode(TrainingSnapshot.self, from: bytes) == entry.snapshot,
              try JSONDecoder().decode(ExperimentRecord.self, from: metadata) == entry.record
        else { throw ExperimentError.inconsistentRecord }
        entry.revision = try store.save(id, metadata: metadata, snapshot: bytes, expectedRevision: entry.revision)
    }

    func load(_ id: UUID, previous: Bool = false) throws -> Entry {
        let files = try store.load(id, previous: previous)
        let record = try JSONDecoder().decode(ExperimentRecord.self, from: files.metadata)
        let snapshot = try PropertyListDecoder().decode(TrainingSnapshot.self, from: files.snapshot)
        try check(record, snapshot, id: id)
        if record.environment == .current {
            let data = try record.config.dataset.load()
            guard data.identity == record.dataset else { throw ExperimentError.incompatibleData }
            _ = try Trainer(restoring: snapshot, dataset: data)
        }
        return Entry(record: record, snapshot: snapshot, revision: files.revision)
    }
}
