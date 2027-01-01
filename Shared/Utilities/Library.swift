import BlackBoxApplication
import Foundation
import Observation

/// 单窗口共用一份目录索引。页面各自持有详情、编辑草稿或诊断。
@MainActor @Observable
final class Library {
    private(set) var api: BlackBoxApplication.BlackBox?
    private(set) var rows: [LibraryRow] = []
    private(set) var exampleID: UUID?
    private(set) var error: String?
    private(set) var loading = false

    var readable: [LibraryRow] { rows.filter { $0.issue == nil } }

    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            if api == nil {
                let (client, firstLaunch) = try await Self.connect()
                api = client
                if firstLaunch {
                    let id = try await client.experiments.openDemo()
                    UserDefaults.standard.set(id.uuidString, forKey: "bundledExampleID")
                }
            }
            exampleID = UserDefaults.standard.string(forKey: "bundledExampleID").flatMap(UUID.init)
            guard let api else { return }
            rows = try await api.experiments.list()
            error = nil
        } catch {
            self.error = "The local library could not be opened. Check your storage and try again."
        }
    }

    private nonisolated static func connect() async throws -> (BlackBoxApplication.BlackBox, Bool) {
        let manager = FileManager()
        let support = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                      appropriateFor: nil, create: true)
        let root = support.appending(path: "BlackBox/Experiments", directoryHint: .isDirectory)
        let isNew = !manager.fileExists(atPath: root.path)
        return (try BlackBoxApplication.BlackBox(root: root), isNew)
    }
}
