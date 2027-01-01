import SwiftUI
import BlackBoxApplication

extension Configuration {
    var widths: [Int] {
        let input: Int = switch dataset {
        case .mnist: 784
        case .sine: 1
        default: 2
        }
        return [input] + training.network.hidden.map(\.width) + [dataset == .mnist ? 10 : 1]
    }
}

/// 按真实配置绘制分层示意图。节点数量设上限，标注始终显示完整维度。
struct NetworkSketch: View {
    let widths: [Int]
    var body: some View {
        Canvas { context, size in
            let radius: CGFloat = 4
            let step = (size.width - 46) / CGFloat(max(1, widths.count - 1))
            let layers = widths.enumerated().map { layer, width -> [CGPoint] in
                let count = min(width, 8)
                let gap = min((size.height - 48) / CGFloat(max(1, count - 1)), count <= 2 ? 62 : 26)
                return (0..<count).map { node in
                    CGPoint(x: 23 + CGFloat(layer) * step,
                            y: (size.height - 20) / 2 + (CGFloat(node) - CGFloat(count - 1) / 2) * gap)
                }
            }
            let sky = Color(red: 0.49, green: 0.80, blue: 1)
            let mint = Color(red: 0.42, green: 1, blue: 0.83)
            for (index, layer) in layers.enumerated() {
                let hue = index == layers.count - 1 ? mint : (index == 0 ? Color.white : sky)
                if index > 0 {
                    for (a, start) in layers[index - 1].enumerated() {
                        for (b, end) in layer.enumerated() {
                            let active = (a + b * 3 + index) % 5 == 1
                            var path = Path()
                            path.move(to: start)
                            path.addLine(to: end)
                            context.stroke(path, with: .color(active ? mint.opacity(0.72) : sky.opacity(0.25)),
                                           lineWidth: active ? 1.25 : 0.75)
                        }
                    }
                }
                for point in layer {
                    func dot(_ r: CGFloat) -> Path {
                        Path(ellipseIn: CGRect(x: point.x-r, y: point.y-r, width: 2*r, height: 2*r))
                    }
                    context.fill(dot(11), with: .color(hue.opacity(0.08)))
                    context.fill(dot(radius + 1), with: .color(Lab.ink))
                    context.stroke(dot(radius), with: .color(hue), lineWidth: 1.6)
                    context.fill(dot(1.6), with: .color(hue))
                }
                let label = Text(String(widths[index])).font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.8))
                context.draw(label, at: CGPoint(x: 23 + CGFloat(index) * step, y: size.height - 8))
            }
        }
        .accessibilityLabel("Network layer sizes, \(widths.map(String.init).joined(separator: ", "))")
    }
}

struct NetworkPanel<Content: View>: View {
    let widths: [Int]
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 20) {
            content().frame(maxWidth: .infinity, alignment: .leading)
            NetworkSketch(widths: widths)
                .frame(maxWidth: .infinity).frame(height: 180)
                .help("Layer sizes are shown below each column. Wide layers are condensed.")
        }
        .padding(.vertical, 24).padding(.horizontal, 30)
        .foregroundStyle(.white)
        .background {
            ZStack {
                LinearGradient(colors: [Lab.ink, Color(red: 0.13, green: 0.17, blue: 0.37),
                                        Color(red: 0.10, green: 0.25, blue: 0.36)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    for x in stride(from: 8.0, to: size.width, by: 16) {
                        for y in stride(from: 8.0, to: size.height, by: 16) {
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)),
                                         with: .color(.white.opacity(0.13 * x / size.width)))
                        }
                    }
                }
            }
        }.clipShape(.rect(cornerRadius: 19))
    }
}
