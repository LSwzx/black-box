import SwiftUI
import BlackBoxApplication

struct DecisionPlot: View {
    let id: UUID
    let analysis: Analysis
    let running: Bool
    @State private var model = BoundaryModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Decision boundary").font(.headline)
                    .help("The line separates the classes predicted by the model.")
                Spacer()
                if let frame = model.frame {
                    Text("Step \(frame.step)").overline().monospacedDigit()
                }
            }
            if model.failed {
                ContentUnavailableView("Map unavailable", systemImage: "square.grid.3x3")
            } else if let frame = model.frame {
                let map = frame.map
                HStack(alignment: .top, spacing: 5) {
                    VStack(alignment: .trailing) {
                        Text(axis(map.yRange.upperBound))
                        Spacer()
                        Text("x₂").italic()
                        Spacer()
                        Text(axis(map.yRange.lowerBound))
                    }
                    BoundaryCanvas(map: map)
                }.font(.caption.monospacedDigit())
                HStack {
                    Text(axis(map.xRange.lowerBound))
                    Spacer()
                    Text("x₁").italic()
                    Spacer()
                    Text(axis(map.xRange.upperBound))
                }.font(.caption.monospacedDigit()).padding(.leading, 35)
                HStack {
                    Label("Class 0", systemImage: "circle.fill").foregroundStyle(.blue)
                    Label("Class 1", systemImage: "square.fill").foregroundStyle(.orange)
                }.font(.callout)
                Text("Shading shows predictions. Markers show training labels.").overline()
            } else {
                Spacer()
                ProgressView().frame(maxWidth: .infinity)
                Spacer()
            }
        }.frame(height: 390)
            .task(id: running) { await model.observe(id: id, api: analysis, running: running) }
    }

    private func axis(_ x: Float) -> String {
        x.formatted(.number.precision(.fractionLength(2)))
    }
}

private struct BoundaryCanvas: View {
    let map: Boundary

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: 5, y: 5)
            let size = CGSize(width: max(1, size.width - 10), height: max(1, size.height - 10))
            let n = map.resolution
            let dx = size.width / CGFloat(n-1)
            let dy = size.height / CGFloat(n-1)
            let bounds = CGRect(origin: .zero, size: size)
            var zero = Path(), one = Path(), contour = Path()
            // 网格只由预测分类填充。相邻格预测不同的中垂线构成离散边界。
            for index in map.grid.indices {
                let column = index % n, row = index / n
                let x = CGFloat(column)*dx, y = size.height-CGFloat(row)*dy
                let current = map.grid[index].predictedClass
                let cell = CGRect(x:x-dx/2,y:y-dy/2,width:dx,height:dy).intersection(bounds)
                if current == 0 { zero.addRect(cell) } else { one.addRect(cell) }
                if column+1 < n, current != map.grid[index+1].predictedClass {
                    contour.move(to: CGPoint(x:cell.maxX,y:cell.minY))
                    contour.addLine(to: CGPoint(x:cell.maxX,y:cell.maxY))
                }
                if row+1 < n, current != map.grid[index+n].predictedClass {
                    contour.move(to: CGPoint(x:cell.minX,y:cell.minY))
                    contour.addLine(to: CGPoint(x:cell.maxX,y:cell.minY))
                }
            }
            context.fill(zero, with: .color(.blue.opacity(0.16)))
            context.fill(one, with: .color(.orange.opacity(0.18)))
            context.stroke(contour, with: .color(.primary.opacity(0.82)), lineWidth: 1.5)
            context.stroke(Path(bounds), with: .color(.secondary.opacity(0.3)))
            func position(_ x: Float, _ range: ClosedRange<Float>) -> CGFloat {
                let span = range.upperBound-range.lowerBound
                return span > 0 ? CGFloat((x-range.lowerBound)/span) : 0.5
            }
            for point in map.samples {
                let x = position(point.x, map.xRange)*size.width
                let y = (1-position(point.y, map.yRange))*size.height
                let rect = CGRect(x:x-3.6,y:y-3.6,width:7.2,height:7.2)
                let marker = point.label == 0 ? Path(ellipseIn: rect) : Path(rect)
                context.fill(marker, with: .color(point.label == 0 ? .blue : .orange))
                context.stroke(marker, with: .color(.white), lineWidth: 0.8)
            }
        }
        .padding(4)
        .accessibilityLabel("Decision boundary")
        .accessibilityValue("\(map.samples.count) training points, \(map.grid.count) predictions")
    }
}
