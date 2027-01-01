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
    let api: Training
    @State private var model = MonitorModel()

    var body: some View {
        ExperimentPicker(selection: $model.selection, title: "Training Monitor") { id in
            VStack(alignment: .leading, spacing: 20) {
                if let points = model.points {
                    if let last = points.last {
                        Text("Training loss").font(.title2.bold())
                        Text("Epoch \(last.epoch)   ·   Loss \(last.loss, format: .number.precision(.fractionLength(4)))")
                        LossPlot(points: points).frame(height: 250).chartXAxisLabel("Epoch")
                    } else {
                        ContentUnavailableView("No saved epochs", systemImage: "waveform.path.ecg",
                            description: Text("This experiment has no training history yet."))
                    }
                } else if model.failed {
                    Text("Training history is unavailable.")
                } else { ProgressView() }
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading).surface()
                .task(id: id) { await model.load(id, using: api) }
        }
    }
}
