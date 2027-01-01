import Foundation

public enum StorageError: Error, Equatable, Sendable {
    case missing, corrupt, unsupported(Int), conflict, invalidRoot, io(String)
}

public struct StoredFiles: Sendable, Equatable {
    public let revision: Int
    public let metadata: Data
    public let snapshot: Data
}

public struct StorageItem: Sendable {
    public let id: UUID
    public let revision: Int?
    public let issue: StorageError?
}

private struct Manifest: Codable {
    let version: Int
    let id: UUID
    let revision: Int
    let metadata: String
    let snapshot: String
    let snapshotSize: Int?
}

/// 单进程本地存储。只有完整代目录对读取方可见。
public struct FileStore: Sendable {
    private let root: URL
    private static let lock = NSLock()

    public init(root: URL) throws {
        guard root.isFileURL, (root.host ?? "").isEmpty,
              !root.path.hasPrefix("//") else { throw StorageError.invalidRoot }
        self.root = root.standardizedFileURL
        try transaction { fm in
            try fm.createDirectory(at: self.root, withIntermediateDirectories: true)
        }
    }

    private func transaction<T>(_ body: (FileManager) throws -> T) throws -> T {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        // 每次同步事务独占一个文件管理器，不把它存入跨任务传递的 FileStore。
        do { return try body(FileManager()) }
        catch let error as StorageError { throw error }
        catch { throw StorageError.io(String(describing: error)) }
    }

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString) }

    private func revisions(_ id: UUID, using fm: FileManager) throws -> [Int] {
        let dir = folder(id)
        guard fm.fileExists(atPath: dir.path) else { return [] }
        let attrs = try fm.attributesOfItem(atPath: dir.path)
        guard attrs[.type] as? FileAttributeType == .typeDirectory else { throw StorageError.invalidRoot }
        return try fm.contentsOfDirectory(atPath: dir.path).compactMap {
            guard let n = Int($0), n > 0, String(n) == $0 else { return nil }
            return n
        }.sorted(by: >)
    }

    // 校验意外截断与位翻转，不作为防篡改签名。
    private func checksum(_ data: Data) -> String {
        var state: UInt64 = 14695981039346656037
        for byte in data { state = (state ^ UInt64(byte)) &* 1099511628211 }
        return String(state, radix: 16)
    }

    private func header(_ dir: URL, id: UUID, revision: Int, using fm: FileManager) throws -> (Manifest, Data) {
        func bytes(_ file: String) throws -> Data {
            let url = dir.appendingPathComponent(file)
            guard fm.fileExists(atPath: url.path) else { throw StorageError.corrupt }
            return try Data(contentsOf: url)
        }
        let data = try bytes("manifest.json")
        struct Header: Decodable { let version: Int }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { throw StorageError.corrupt }
        guard header.version == 1 else { throw StorageError.unsupported(header.version) }
        guard let manifest = try? decoder.decode(Manifest.self, from: data),
              manifest.id == id, manifest.revision == revision else { throw StorageError.corrupt }
        let metadata = try bytes("record.json")
        guard checksum(metadata) == manifest.metadata else { throw StorageError.corrupt }
        let path = dir.appendingPathComponent("state.bin").path
        guard fm.fileExists(atPath: path) else { throw StorageError.corrupt }
        let attrs = try fm.attributesOfItem(atPath: path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber, size.intValue > 0,
              manifest.snapshotSize == nil || manifest.snapshotSize == size.intValue
        else { throw StorageError.corrupt }
        return (manifest, metadata)
    }

    /// 仅检查清单、元数据和快照文件长度，不能代替完整加载。
    public func metadata(_ id: UUID) throws -> (revision: Int, bytes: Data) {
        try transaction { fm in
            guard let revision = try revisions(id, using: fm).first else { throw StorageError.missing }
            let dir = folder(id).appendingPathComponent(String(revision))
            return (revision, try header(dir, id: id, revision: revision, using: fm).1)
        }
    }

    private func read(_ dir: URL, id: UUID, revision: Int, using fm: FileManager) throws -> StoredFiles {
        let (manifest, metadata) = try header(dir, id: id, revision: revision, using: fm)
        let snapshot = try Data(contentsOf: dir.appendingPathComponent("state.bin"))
        guard checksum(snapshot) == manifest.snapshot
        else { throw StorageError.corrupt }
        return StoredFiles(revision: revision, metadata: metadata, snapshot: snapshot)
    }

    public func load(_ id: UUID, previous: Bool = false) throws -> StoredFiles {
        try transaction { fm in
            let versions = try revisions(id, using: fm)
            guard let revision = versions.dropFirst(previous ? 1 : 0).first else { throw StorageError.missing }
            return try read(folder(id).appendingPathComponent(String(revision)), id: id, revision: revision, using: fm)
        }
    }

    /// 只枚举目录和代号。单项故障不影响其他实验。
    public func scan() throws -> [StorageItem] {
        let names = try transaction { fm in try fm.contentsOfDirectory(atPath: root.path) }
        return names.sorted().compactMap { name in
            guard let id = UUID(uuidString: name) else { return nil }
            do {
                guard let latest = try latestRevision(id) else { return nil }
                return StorageItem(id: id, revision: latest, issue: nil)
            } catch {
                return StorageItem(id: id, revision: nil,
                                   issue: error as? StorageError ?? .io("enumeration"))
            }
        }
    }

    public func latestRevision(_ id: UUID) throws -> Int? {
        try transaction { fm in try revisions(id, using: fm).first }
    }

    public func list() throws -> [UUID] {
        try scan().filter { $0.issue == nil }.map(\.id)
    }

    /// 已确认的损坏项只移出活动库，连同可能有效的上一代一起保留。
    public func quarantine(_ id: UUID, expectedRevision: Int) throws {
        try transaction { fm in
            guard try revisions(id, using: fm).first == expectedRevision else { throw StorageError.conflict }
            let destination = ".quarantine-" + id.uuidString + "-" + UUID().uuidString
            try fm.moveItem(at: folder(id), to: root.appendingPathComponent(destination))
        }
    }

    @discardableResult
    public func save(_ id: UUID, metadata: Data, snapshot: Data, expectedRevision: Int) throws -> Int {
        try transaction { fm in
            guard !snapshot.isEmpty,
                  (try? JSONSerialization.jsonObject(with: metadata)) != nil else { throw StorageError.corrupt }
            let versions = try revisions(id, using: fm)
            let current = versions.first ?? 0
            guard current == expectedRevision, current < Int.max else { throw StorageError.conflict }
            if current > 0 {
                let prior = try read(folder(id).appendingPathComponent(String(current)), id: id, revision: current, using: fm)
                if prior.metadata == metadata && prior.snapshot == snapshot { return current }
            }
            let revision = current + 1
            let dir = folder(id)
            let staging = dir.appendingPathComponent(".pending-" + UUID().uuidString)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: staging) }
            let manifest = Manifest(version: 1, id: id, revision: revision,
                                    metadata: checksum(metadata), snapshot: checksum(snapshot),
                                    snapshotSize: snapshot.count)
            try metadata.write(to: staging.appendingPathComponent("record.json"))
            try snapshot.write(to: staging.appendingPathComponent("state.bin"))
            try JSONEncoder().encode(manifest).write(to: staging.appendingPathComponent("manifest.json"))
            let check = try read(staging, id: id, revision: revision, using: fm)
            guard check.metadata == metadata && check.snapshot == snapshot else { throw StorageError.corrupt }
            try fm.moveItem(at: staging, to: dir.appendingPathComponent(String(revision)))
            // 发布完成后清理更旧的代，清理失败不影响新代可读性。
            for old in versions.dropFirst() { try? fm.removeItem(at: dir.appendingPathComponent(String(old))) }
            return revision
        }
    }

    public func delete(_ id: UUID, expectedRevision: Int) throws {
        try transaction { fm in
            guard let latest = try revisions(id, using: fm).first else { throw StorageError.missing }
            guard latest == expectedRevision else { throw StorageError.conflict }
            let trash = root.appendingPathComponent(".deleted-" + UUID().uuidString)
            try fm.moveItem(at: folder(id), to: trash)
            try fm.removeItem(at: trash)
        }
    }
}
