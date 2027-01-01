import SwiftUI

enum Lab {
    static let ink = Color(red: 0.085, green: 0.104, blue: 0.18)
    static let blue = Color(red: 0.28, green: 0.36, blue: 0.87)
    static let mint = Color(red: 0.11, green: 0.65, blue: 0.54)
    static let border = Color.primary.opacity(0.095)
}

extension View {
    func surface() -> some View {
        background(.background, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Lab.border) }
    }

    func overline() -> some View {
        font(.system(size: 10, weight: .bold)).tracking(1.45).textCase(.uppercase)
    }
}
