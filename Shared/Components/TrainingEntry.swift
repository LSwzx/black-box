import SwiftUI
import BlackBoxApplication

/// 已完成的记录始终只读。用户明确创建副本后才可以训练新的模型。
struct TrainingEntry: View {
    let record: Experiment
    @Environment(Library.self) private var library
    @Environment(MonitorModel.self) private var model
    @Environment(Navigation.self) private var route
    @State private var copying = false
    @State private var failed = false

    var body: some View {
        if model.locked {
            Button("View Training", systemImage: Page.monitor.icon) { route.show(.monitor, experiment: model.id) }
        } else if record.canStart || record.continuation == .resumeExactly {
            Button("Training Monitor", systemImage: Page.monitor.icon) {
                route.show(.monitor, experiment: record.id)
            }
        } else {
            Button("Create Training Copy", systemImage: "plus.square.on.square") {
                guard let api = library.api else { return }
                copying = true
                Task {
                    defer { copying = false }
                    do {
                        let id = try await api.experiments.create(name: String(record.name.prefix(90)) + " · Copy", config: record.config)
                        await library.refresh()
                        route.show(.monitor, experiment: id)
                    } catch { failed = true }
                }
            }
            .disabled(copying)
            .help("Create a fresh experiment with the same configuration. The original stays unchanged.")
            .alert("Could not create a training copy.", isPresented: $failed) {}
        }
    }
}
