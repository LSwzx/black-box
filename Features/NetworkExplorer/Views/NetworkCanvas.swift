import SwiftUI
import BlackBoxApplication

private struct Diagram {
    let size: CGSize
    let widths: [Int]
    let offsets: [Int]
    let limit: Int

    func range(_ layer: Int) -> Range<Int> {
        offsets[layer]..<min(widths[layer], offsets[layer] + limit)
    }

    func point(_ layer: Int, _ unit: Int) -> CGPoint {
        let cells = range(layer)
        let gap = min(64, (size.height - 50) / CGFloat(max(1, cells.count - 1)))
        return CGPoint(x: size.width * (CGFloat(layer) + 0.5) / CGFloat(widths.count),
                       y: size.height / 2 + (CGFloat(unit - cells.lowerBound) - CGFloat(cells.count - 1) / 2) * gap)
    }

    func hit(_ p: CGPoint) -> Probe? {
        var closest: Probe?
        var distance = 7.0
        for layer in widths.indices {
            for j in range(layer) {
                let end = point(layer, j)
                if hypot(end.x-p.x, end.y-p.y) < 15 { return Probe(layer: layer, unit: j) }
                guard layer > 0 else { continue }
                for i in range(layer-1) {
                    let start = point(layer-1, i)
                    let dx = end.x - start.x, dy = end.y - start.y
                    let t = ((p.x-start.x)*dx + (p.y-start.y)*dy) / (dx*dx + dy*dy)
                    guard t > 0, t < 1 else { continue }
                    let d = hypot(p.x-start.x-t*dx, p.y-start.y-t*dy)
                    if d < distance {
                        closest = Probe(layer: layer, unit: j, source: i)
                        distance = d
                    }
                }
            }
        }
        return closest
    }
}

struct NetworkCanvas: View {
    let snapshot: NetworkSnapshot
    let model: ExplorerModel

    var body: some View {
        let widths = snapshot.widths
        let probe = model.probe
        let offsets = model.offsets
        let limit = model.limit
        let active = model.active
        let values = widths.indices.map { l in
            (offsets[l]..<min(widths[l], offsets[l]+limit)).map { model.value(l, $0) }
        }
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(widths.indices, id: \.self) { i in
                    VStack(spacing: 6) {
                        Button {
                            model.select(i, offsets[i])
                        } label: {
                            VStack(spacing: 3) {
                                if i == 0 { Text("Input") }
                                else if i == widths.count-1 { Text("Output") }
                                else { Text("Hidden \(i)") }
                                Text(i == 0 ? String(widths[i]) : "\(widths[i]) · \(snapshot.names[i])")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }.fontWeight(.semibold)
                        }.buttonStyle(.plain).foregroundStyle(active == i ? Color.accentColor : .primary)
                        HStack(spacing: 3) {
                            if widths[i] > limit {
                                Button { model.select(i, offsets[i]-limit) } label: { Image(systemName: "chevron.left") }
                                    .disabled(offsets[i] == 0).help("Previous neurons")
                                Text("\(offsets[i]+1)–\(min(offsets[i]+limit, widths[i]))")
                                Button { model.select(i, offsets[i]+limit) } label: { Image(systemName: "chevron.right") }
                                    .disabled(offsets[i]+limit >= widths[i]).help("Next neurons")
                            }
                        }.font(.caption.monospacedDigit()).buttonStyle(.borderless).frame(height: 17)
                    }.frame(maxWidth: .infinity)
                }
            }
            GeometryReader { geo in
                let height = max(geo.size.height, CGFloat(min(widths.max() ?? 1, limit)) * 40 + 14)
                let diagram = Diagram(size: CGSize(width: geo.size.width, height: height),
                                      widths: widths, offsets: offsets, limit: limit)
                ScrollView {
                    Canvas { context, size in
                        if let active {
                            let w = size.width / CGFloat(widths.count)
                            let rect = CGRect(x: CGFloat(active)*w + 5, y: 0, width: w-10, height: size.height)
                            context.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(.accentColor.opacity(0.07)))
                        }
                        for layer in 1..<widths.count {
                            let matrix = snapshot.weights[layer-1]
                            let peak = max(0.000001, matrix.absoluteStatistics.maximum)
                            for i in diagram.range(layer-1) {
                                for j in diagram.range(layer) {
                                    let weight = matrix.weights[i*matrix.columns+j]
                                    let selected = layer == probe.layer && probe.unit == j && (probe.source == nil || probe.source == i)
                                    let magnitude = Double(abs(weight)/peak)
                                    var line = Path()
                                    line.move(to: diagram.point(layer-1,i))
                                    line.addLine(to: diagram.point(layer,j))
                                    let color = weight == 0 ? Color.secondary : (weight > 0 ? Lab.positive : Lab.negative)
                                    let opacity = selected ? 0.98 : (limit > 8 ? 0.045 : 0.20 + 0.46*magnitude)
                                    context.stroke(line, with: .color(color.opacity(opacity)),
                                                   lineWidth: 0.65 + magnitude * 2.1)
                                }
                            }
                        }
                        for l in widths.indices {
                            for j in diagram.range(l) {
                                let p = diagram.point(l, j)
                                let chosen = (probe.layer == l && probe.unit == j) || (probe.layer == l+1 && probe.source == j)
                                let circle = Path(ellipseIn: CGRect(x:p.x-12, y:p.y-12, width:24, height:24))
                                let color = chosen || l == active ? Color.accentColor : .secondary
                                context.fill(circle, with: .color(Color(nsColor: .textBackgroundColor)))
                                context.stroke(circle, with: .color(color), lineWidth: chosen ? 3 : 1.3)
                                context.draw(Text("\(j+1)").font(.system(size: 10, weight: .medium, design: .monospaced)), at: p)
                                if let value = values[l][j-offsets[l]] {
                                    let label = Text(value.formatted(.number.precision(.fractionLength(2))))
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    context.draw(label, at: CGPoint(x:p.x, y:p.y+20))
                                }
                            }
                        }
                    }
                    .frame(width: geo.size.width, height: height)
                    .contentShape(Rectangle())
                    .overlay {
                        PlotHitArea { point in
                            if let hit = diagram.hit(point) {
                                model.select(hit.layer, hit.unit, from: hit.source)
                            }
                        }
                    }
                    .accessibilityLabel("Network layer sizes, \(widths.map(String.init).joined(separator: ", "))")
                }
            }
        }
    }
}
