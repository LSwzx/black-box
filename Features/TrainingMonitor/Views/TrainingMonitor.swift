import BlackBoxApplication
import SwiftUI
import Charts

struct LossPlot: View {
    let points: [LossPoint]

    var body: some View {
        Chart(points) { point in
            AreaMark(x: .value("Epoch", point.epoch), y: .value("Loss", point.loss))
                .foregroundStyle(.linearGradient(colors: [Color.accentColor.opacity(0.21), Color.accentColor.opacity(0.01)],
                                                 startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Epoch", point.epoch), y: .value("Loss", point.loss))
                .foregroundStyle(Color.accentColor).lineStyle(.init(lineWidth: 2.4, lineJoin: .round))
            if point.id == points.last?.id {
                PointMark(x: .value("Epoch", point.epoch), y: .value("Loss", point.loss))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
        .frame(minHeight: 130)
        .accessibilityLabel("Training loss by epoch")
    }
}

struct TrainingMonitor: View {
    let api: BlackBoxApplication.BlackBox
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var route
    @Environment(MonitorModel.self) private var model
    @State private var confirmCancel = false

    var body: some View {
        @Bindable var model = model
        let rows = library.readable
        let id = model.locked ? model.id : (rows.first { $0.id == route.focus }?.id ?? rows.first?.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Picker("Experiment", selection: Binding(get: { id }, set: { route.focus = $0 })) {
                        ForEach(rows, id: \.id) { row in Text(row.name ?? "").tag(Optional(row.id)) }
                    }.frame(maxWidth: 270, alignment: .leading).disabled(model.locked)
                    if id == library.exampleID { Text("Bundled example").overline() }
                    Spacer()
                    if let record = model.record {
                        StatusLabel(status: model.running ? "running" : record.status.rawValue)
                    }
                }
                if let message = model.error { Text(LocalizedStringKey(message)).foregroundStyle(.orange) }
                if let record = model.record, record.id == id {
                    controls(record)
                    Divider()
                    HStack {
                        Label("Training", systemImage: "circle.fill").foregroundStyle(.blue)
                        Label("Validation", systemImage: "diamond.fill").foregroundStyle(.orange)
                        Spacer()
                        Text(record.optimizerTitle).overline()
                    }.font(.callout)
                    if [.points, .noisyPoints].contains(record.config.dataset) {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 22) {
                                plots(record).frame(minWidth: 390)
                                Divider()
                                decision(record).frame(minWidth: 300, maxWidth: 395)
                            }
                            VStack(spacing: 22) { plots(record); decision(record) }
                        }
                    } else { plots(record) }
                } else if id == nil {
                    ContentUnavailableView("No readable experiments", systemImage: "tray")
                } else if model.error == nil { ProgressView() }
            }.padding(Lab.inset).frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: id) {
            if let id, !model.locked { await model.load(id, api: api) }
        }
        .confirmationDialog("Cancel training?", isPresented: $confirmCancel) {
            Button("Cancel Training", role: .destructive) { perform(.cancel) }
            Button("Keep Experiment", role: .cancel) {}
        } message: { Text("A cancelled run cannot be resumed.") }
    }

    private func controls(_ record: Experiment) -> some View {
        @Bindable var model = model
        let options = record.config.training
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Epoch \(model.epoch) / \(options.epochs)").font(.title2.bold())
                if model.running && model.totalBatches > 0 {
                    Text("Batch \(model.batch) / \(model.totalBatches)").foregroundStyle(.secondary)
                }
                Spacer()
                if model.running {
                    Button("Pause", systemImage: "pause.fill") { perform(.pause) }
                } else if record.canStart || record.continuation == .resumeExactly {
                    Toggle("Paced", isOn: $model.paced).help("Wait 350 ms after each epoch to inspect changes.")
                    Button(record.canStart ? "Start Training" : "Resume", systemImage: "play.fill") {
                        perform(record.canStart ? .start : .resume)
                    }.buttonStyle(.borderedProminent)
                }
                if !model.running && !record.canStart && record.continuation != .resumeExactly {
                    TrainingEntry(record: record)
                }
                if model.running || record.continuation == .resumeExactly {
                    Button("Cancel", role: .destructive) { confirmCancel = true }
                }
            }.monospacedDigit().disabled(model.busy)
            ProgressView(value: Double(model.points.count), total: Double(options.epochs))
            HStack {
                Button("Explore Network", systemImage: Page.explore.icon) { route.show(.explore, experiment: record.id) }
                Button("Researcher", systemImage: Page.researcher.icon) { route.show(.researcher, experiment: record.id) }
                Spacer()
            }
            if record.continuation == .restartOnly && !model.running {
                Text("This run needs a fresh copy for the current environment.").overline()
            }
        }
    }

    private func perform(_ action: MonitorModel.Action) {
        Task { await model.control(action, api: api, library: library) }
    }

    private func decision(_ record: Experiment) -> some View {
        DecisionPlot(id: record.id, analysis: api.analysis, running: model.running).id(record.id)
    }

    private func plots(_ record: Experiment) -> some View {
        VStack(spacing: 22) {
            if model.points.isEmpty {
                ContentUnavailableView("No saved epochs", systemImage: "chart.xyaxis.line",
                                       description: Text("Loss will appear after training."))
            } else {
                MetricChart(points: model.points, score: false, regression: record.config.dataset == .sine)
                    .help("Loss measures prediction error. Lower is better.")
                MetricChart(points: model.points, score: true, regression: record.config.dataset == .sine)
                    .help("Accuracy counts correct predictions. MAE measures average absolute error.")
            }
        }.frame(maxWidth: .infinity)
    }
}
