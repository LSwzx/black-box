import BlackBoxApplication
import Foundation
import Observation

struct LossPoint: Identifiable {
    let epoch: Int
    let loss: Float
    var id: Int { epoch }
}

struct EpochPoint: Identifiable {
    let id: Int
    let training: Float
    let validation: Float
    let trainingScore: Float
    let validationScore: Float

    init?(_ metrics: EpochMetrics) {
        id = metrics.epoch
        training = metrics.training.dataLoss
        validation = metrics.validation.dataLoss
        switch (metrics.training.taskMetrics, metrics.validation.taskMetrics) {
        case let (.classification(a,_), .classification(b,_)), let (.regression(a), .regression(b)):
            trainingScore = a
            validationScore = b
        default: return nil
        }
    }
}

/// 由窗口持有，离开页面不会重启训练或丢失事件。只持有一条活动订阅。
@MainActor @Observable
final class MonitorModel {
    enum Action { case start, pause, resume, cancel }
    private(set) var record: Experiment?
    private(set) var points: [EpochPoint] = []
    private(set) var running = false
    private(set) var busy = false
    private(set) var epoch = 0
    private(set) var batch = 0
    private(set) var totalBatches = 0
    private(set) var error: String?
    var paced = true
    var locked: Bool { running || busy }
    var id: UUID? { record?.id }
    private var observer: Task<Void,Never>?

    func load(_ id: UUID, api: BlackBoxApplication.BlackBox) async {
        guard !locked else { return }
        record = nil
        points = []
        error = nil
        do {
            let value = try await api.experiments.detail(id)
            try Task.checkCancellation()
            apply(value)
        } catch {
            if !Task.isCancelled { self.error = "Could not load this experiment" }
        }
    }

    private func apply(_ value: Experiment) {
        record = value
        points = value.history.compactMap(EpochPoint.init)
        let betweenEpochs = value.cursor.nextOffset == 0 && value.cursor.phase == .training
        epoch = betweenEpochs ? value.history.count : min(value.config.training.epochs, value.cursor.epoch)
        batch = 0
        totalBatches = 0
    }

    func control(_ action: Action, api: BlackBoxApplication.BlackBox, library: Library) async {
        guard let id, !busy else { return }
        busy = true
        defer { busy = false }
        error = nil
        do {
            switch action {
            case .start, .resume:
                guard !running else { return }
                let events = try await api.training.events(for: id)
                if action == .start { try await api.training.start(id, paced: paced) }
                else { try await api.training.resume(id, paced: paced) }
                running = true
                observer = Task { [weak self] in
                    var last = ContinuousClock.now
                    var pending = [EpochPoint]()
                    for await event in events {
                        guard let self, self.id == id, !Task.isCancelled else { return }
                        if event.kind == .epochCompleted, let metrics = event.metrics, let point = EpochPoint(metrics) {
                            pending.append(point)
                        }
                        let terminal = event.status != .running
                        if !terminal && event.kind != .trainingStarted && event.kind != .trainingResumed &&
                            last.duration(to: .now) < .milliseconds(100) { continue }
                        last = .now
                        self.epoch = event.epoch
                        self.batch = event.batch
                        self.totalBatches = event.totalBatches
                        self.points.append(contentsOf: pending)
                        pending.removeAll(keepingCapacity: true)
                        if terminal {
                            await self.finish(id, api: api, library: library, failed: event.kind == .trainingFailed)
                            return
                        }
                    }
                }
                await library.refresh()
            case .pause:
                try await api.training.pause(id)
                await observer?.value
            case .cancel:
                try await api.training.cancel(id)
                if running { await observer?.value }
                else { await finish(id, api: api, library: library, failed: false) }
            }
        } catch {
            self.error = "Training command failed. Check the experiment state and storage."
        }
    }

    private func finish(_ id: UUID, api: BlackBoxApplication.BlackBox, library: Library, failed: Bool) async {
        do {
            let value = try await api.experiments.detail(id)
            apply(value)
            if failed { error = "Training stopped. Check the last saved epoch." }
        } catch { self.error = "Could not reload saved progress." }
        running = false
        observer = nil
        await library.refresh()
    }
}
