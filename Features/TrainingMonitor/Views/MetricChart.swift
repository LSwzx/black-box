import SwiftUI
import Charts

struct MetricChart: View {
    let points: [EpochPoint]
    let score: Bool
    let regression: Bool

    private var title: LocalizedStringKey {
        if regression { return score ? "MAE" : "MSE" }
        return score ? "Accuracy" : "Loss"
    }

    private func value(_ item: EpochPoint, validation: Bool) -> Float {
        if score { return validation ? item.validationScore : item.trainingScore }
        return validation ? item.validation : item.training
    }

    private func display(_ x: Float) -> String {
        score && !regression ? x.formatted(.percent.precision(.fractionLength(1))) : x.readout
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if let last = points.last {
                    Label(display(value(last, validation: false)), systemImage: "circle.fill").foregroundStyle(.blue)
                    Label(display(value(last, validation: true)), systemImage: "diamond.fill").foregroundStyle(.orange)
                }
            }.monospacedDigit()
            Chart {
                ForEach([false,true], id: \.self) { validation in
                    ForEach(points) { item in
                        LineMark(x: .value("Epoch", item.id), y: .value("Value", value(item, validation: validation)),
                                 series: .value("Split", validation ? "Validation" : "Training"))
                            .foregroundStyle(validation ? Color.orange : .blue)
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: validation ? [5,3] : []))
                            .accessibilityLabel(validation ? Text("Validation") : Text("Training"))
                        if item.id == points.last?.id {
                            PointMark(x: .value("Epoch", item.id), y: .value("Value", value(item, validation: validation)))
                                .foregroundStyle(validation ? Color.orange : .blue)
                                .symbol(validation ? .diamond : .circle)
                        }
                    }
                }
            }
            .chartXAxisLabel("Epoch")
            .chartYAxisLabel(title, position: .leading)
            .chartXScale(range: .plotDimension(startPadding: 4, endPadding: 12))
            .chartYScale(domain: .automatic(includesZero: true))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .frame(height: 155)
        }
    }
}
