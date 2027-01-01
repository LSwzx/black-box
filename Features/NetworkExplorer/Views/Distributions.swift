import SwiftUI
import BlackBoxApplication

struct WeightMap: View {
    let matrix: LayerWeights
    let model: ExplorerModel
    var body: some View {
        let item = model.probe
        let start = ((item.source ?? 0) / 64) * 64
        let count = min(64, matrix.rows - start)
        let peak = max(0.000001, matrix.absoluteStatistics.maximum)
        VStack(alignment: .leading, spacing: 6) {
            Text("Weight matrix · \(matrix.rows) × \(matrix.columns)").font(.headline)
            if matrix.rows > count {
                HStack {
                    Text("Rows \(start+1)–\(start+count)")
                    Spacer()
                    Button { model.select(item.layer, item.unit, from: start-64) } label: { Image(systemName: "chevron.up") }
                        .disabled(start == 0).help("Previous rows")
                    Button { model.select(item.layer, item.unit, from: start+64) } label: { Image(systemName: "chevron.down") }
                        .disabled(start+count >= matrix.rows).help("Next rows")
                }
            }
            GeometryReader { geo in
                let w = geo.size.width / CGFloat(matrix.columns)
                let h = geo.size.height / CGFloat(count)
                Canvas { context, _ in
                    for row in 0..<count {
                        for col in 0..<matrix.columns {
                            let weight = matrix.weights[(row+start)*matrix.columns+col]
                            let color = weight == 0 ? Color.secondary : (weight > 0 ? Lab.positive : Lab.negative)
                            let cell = CGRect(x:CGFloat(col)*w,y:CGFloat(row)*h,width:w,height:h)
                            context.fill(Path(cell), with: .color(color.opacity(0.08 + 0.92*sqrt(Double(abs(weight)/peak)))))
                        }
                    }
                    let selection = CGRect(x: CGFloat(item.unit)*w, y: CGFloat((item.source ?? 0)-start)*h, width: w, height: h)
                    context.stroke(Path(selection.insetBy(dx: 0.5, dy: 0.5)), with: .color(.primary), lineWidth: 1.5)
                }
                .contentShape(Rectangle())
                .overlay {
                    PlotHitArea { p in
                        let row = min(count-1, max(0,Int(p.y/h)))
                        let col = min(matrix.columns-1, max(0,Int(p.x/w)))
                        model.select(item.layer, col, from: start+row)
                    }
                }
            }.frame(height: min(196, max(50, CGFloat(count)*5)))
            Text("Rows: inputs · Columns: outputs").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ActivationDistribution: View {
    let trace: ForwardTrace
    let layer: Int

    var body: some View {
        let values = trace.layers[layer].neuronValues
        let stats = trace.layers[layer].statistics
        let lo = Double(stats.minimum)
        let span = Double(stats.maximum) - lo
        let bins = values.reduce(into: Array(repeating: 0, count: span == 0 ? 1 : 12)) { result, x in
            let index = span == 0 ? 0 : min(11, Int(12 * (Double(x)-lo) / span))
            result[index] += 1
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Activation distribution").font(.headline)
            Canvas { context, size in
                let width = size.width / CGFloat(bins.count)
                let maxCount = CGFloat(bins.max() ?? 1)
                for (index, count) in bins.enumerated() {
                    let height = CGFloat(count) / maxCount * size.height
                    context.fill(Path(CGRect(x: CGFloat(index)*width, y: size.height-height, width: width-2, height: height)),
                                 with: .color(.accentColor))
                }
            }.frame(height: 50)
                .accessibilityLabel("Bin counts: \(bins.map(String.init).joined(separator: ", "))")
                .help("Bar height counts neurons in each interval, from minimum to maximum.")
            HStack {
                metric("Min", stats.minimum)
                Spacer()
                metric("Mean", stats.mean)
                Spacer()
                metric("Max", stats.maximum)
            }
        }
    }

    private func metric(_ name: LocalizedStringKey, _ value: Float) -> some View {
        VStack(alignment: .leading) {
            Text(name).foregroundStyle(.secondary)
            Text(value.readout).monospacedDigit()
        }.font(.callout)
    }
}
