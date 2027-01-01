import SwiftUI
import BlackBoxApplication

struct Dashboard: View {
    let api: Experiments
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var route
    @State private var model = DashboardModel()

    private struct Selection: Hashable {
        let id: UUID?
        let revision: Int?
    }

    var body: some View {
        let latestID = library.readable.first?.id
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label("Black Box", systemImage: "cube.transparent").font(.title2.bold())
                    Spacer()
                    if let example = library.exampleID, library.readable.contains(where: { $0.id == example }) {
                        Button("Open Example Experiment") { route.show(.explore, experiment: example) }
                    }
                    if library.rows.count == 1 { Text("1 local experiment") }
                    else { Text("\(library.rows.count) local experiments") }
                }.foregroundStyle(.secondary)
                Divider()
                if let record = model.latest {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(record.id == library.exampleID ? LocalizedStringKey("Bundled example") : "Latest experiment").overline()
                            Text(record.name).font(.title.bold()).lineLimit(2)
                        }
                        StatusLabel(status: record.status.rawValue)
                        Spacer()
                        Button("Explore Network", systemImage: Page.explore.icon) { route.show(.explore, experiment: record.id) }
                            .buttonStyle(.borderedProminent)
                        NavigationLink(value: record.id) {
                            Text("Open experiment")
                        }
                    }
                    NetworkPanel(widths: record.config.widths) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(record.history.count) of \(record.config.training.epochs) epochs   ·   \(record.optimizerTitle)").overline()
                            if let last = record.history.last {
                                HStack {
                                    Text("Training loss")
                                    Text(last.training.dataLoss.readout).monospacedDigit().bold()
                                }
                                LossPlot(points: record.history.map { LossPoint(epoch: $0.epoch, loss: $0.training.dataLoss) })
                            } else {
                                Text("Loss will appear after training.")
                            }
                        }
                    }
                    HStack {
                        Button("Training Monitor", systemImage: Page.monitor.icon) { route.show(.monitor, experiment: record.id) }
                        if record.status == .completed { TrainingEntry(record: record) }
                        Button("Researcher", systemImage: Page.researcher.icon) { route.show(.researcher, experiment: record.id) }
                    }
                } else if model.failed || latestID == nil {
                    ContentUnavailableView {
                        Label(model.failed ? LocalizedStringKey("Experiment unavailable") : "Start an experiment", systemImage: "tray")
                    } actions: {
                        Button("Create Experiment") { route.show(.builder) }
                    }
                } else { ProgressView() }
                Divider()
                HStack {
                    Text("Recent experiments").font(.title3.bold())
                    Spacer()
                    Button("View all") { route.show(.library) }.buttonStyle(.link)
                }
                ForEach(library.rows.prefix(3), id: \.id) { item in ExperimentRow(item: item) }
            }.padding(Lab.inset)
        }
        .task(id: Selection(id: latestID, revision: library.readable.first?.revision)) { await model.load(latestID, from: api) }
    }
}
