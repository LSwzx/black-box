import AppKit
import SwiftUI

/// Canvas 在滚动容器内的局部坐标由 AppKit 转换，滚动、缩放后仍以左上角为原点。
struct PlotHitArea: NSViewRepresentable {
    let select: (CGPoint) -> Void

    func makeNSView(context: Context) -> Target { Target() }
    func updateNSView(_ view: Target, context: Context) { view.select = select }

    final class Target: NSView {
        var select: ((CGPoint) -> Void)?
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if bounds.contains(point) { select?(point) }
        }
    }
}
