import SwiftUI

enum Lab {
    static let blue = Color(red: 0.24, green: 0.43, blue: 0.90)
    static let mint = Color(red: 0.06, green: 0.66, blue: 0.53)
    static let positive = Color.teal
    static let negative = Color.orange
    static let inset: CGFloat = 24
}

extension View {
    func overline() -> some View {
        font(.callout.weight(.medium)).foregroundStyle(.secondary)
    }
}

extension Float {
    var readout: String { formatted(.number.precision(.fractionLength(4))) }
}
