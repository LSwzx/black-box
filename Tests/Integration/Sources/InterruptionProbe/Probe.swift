import Foundation
import NeuralEngine
import ExperimentCore

@main struct Probe {
    static func main() async throws {
        guard CommandLine.arguments.count == 3 else { throw ExperimentError.invalidTransition }
        let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let manager = try ExperimentManager(root: root)
        if CommandLine.arguments[1] == "sample" {
            guard try await manager.list().isEmpty else { throw ExperimentError.busy }
            let id = try await manager.create(name: "Noisy Points", config: .demo(.noisyPoints))
            try await manager.start(id)
            let result = try await manager.wait(id)
            guard result.status == .completed else { throw ExperimentError.incomplete }
            print(id.uuidString)
            return
        }
        if CommandLine.arguments[1] == "interrupt" {
            guard try await manager.list().isEmpty else { throw ExperimentError.busy }
            let id = try await manager.create(name: "Interrupted", config: .demo())
            try await manager.start(id)
            while true {
                let current = try await manager.detail(id)
                guard current.status == .running else { throw ExperimentError.invalidTransition }
                // 不调用 pause、cancel 或保存接口，直接结束本测试进程。
                if !current.history.isEmpty { exit(73) }
                await Task.yield()
            }
        }
        guard CommandLine.arguments[1] == "resume", let item = try await manager.list().first
        else { throw ExperimentError.incomplete }
        let saved = try await manager.detail(item.id)
        guard saved.status == .interrupted, !saved.history.isEmpty else { throw ExperimentError.incomplete }
        try await manager.resume(saved.id)
        let result = try await manager.wait(saved.id)
        let copy = try await manager.reproduce(saved.id, name: "Reference")
        _ = try await manager.wait(copy)
        let resumed = try await manager.savedSnapshot(saved.id)
        let reference = try await manager.savedSnapshot(copy)
        guard result.status == .completed, resumed == reference else { throw ExperimentError.inconsistentRecord }
        print("恢复前轮数=\(saved.history.count) 最终轮数=\(result.history.count) 快照完全相等")
    }
}
