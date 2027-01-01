import BlackBoxApplication
import Foundation
import Observation

struct BoundaryFrame: Sendable {
    let map: Boundary
    let step: UInt64
}

@MainActor @Observable
final class BoundaryModel {
    private(set) var frame: BoundaryFrame?
    private(set) var failed = false

    /// 只有可见的二维图在更新。一次只算一张，训练进行中复用活动模型的只读快照。
    func observe(id: UUID, api: Analysis, running: Bool) async {
        failed = false
        repeat {
            do {
                let snapshot = try await api.inspect(id)
                try Task.checkCancellation()
                if frame?.step != snapshot.cursor.step || !running {
                    let result = try await snapshot.boundary(resolution: running ? 28 : 48)
                    try Task.checkCancellation()
                    frame = BoundaryFrame(map: result, step: snapshot.cursor.step)
                }
                if running { try await Task.sleep(for: .milliseconds(420)) }
            } catch {
                if !Task.isCancelled { failed = true }
                return
            }
        } while running && !Task.isCancelled
    }
}
