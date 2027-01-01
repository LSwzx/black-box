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
            for (index, layer) in layers.enumerated() {
                if index > 0 {
                    var lines = Path()
                    for start in layers[index-1] {
                        for end in layer {
                            lines.move(to: start)
                            lines.addLine(to: end)
                        }
                    }
                    context.stroke(lines, with: .color(.secondary.opacity(0.48)), lineWidth: 0.8)
                }
                for point in layer {
                    let circle = Path(ellipseIn: CGRect(x: point.x-radius, y: point.y-radius, width: radius*2, height: radius*2))
                    context.fill(circle, with: .color(index == layers.count-1 ? Lab.mint : Lab.blue))
                }
                let label = Text(String(widths[index])).font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary)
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
        .padding(.vertical, 8)
    }
}
