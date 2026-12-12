import SwiftUI

/// Static layers keep the ocean backdrop inexpensive while native materials
/// adapt to the user's contrast and transparency accessibility preferences.
struct OceanBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.015, green: 0.055, blue: 0.075)
            LinearGradient(colors: [Color(red: 0.025, green: 0.25, blue: 0.28), .clear, Color(red: 0.02, green: 0.10, blue: 0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color.tide.opacity(0.28), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 650)
        }.ignoresSafeArea()
    }
}

struct OceanGlass: ViewModifier {
    var radius: CGFloat = 20
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduceTransparency {
            content.background(Color(red: 0.06, green: 0.14, blue: 0.17), in: shape)
        } else if #available(macOS 26.0, *) {
            content.glassEffect(.regular.tint(Color.tide.opacity(0.06)), in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04), .white.opacity(0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        }
    }
}

extension View {
    func oceanGlass(radius: CGFloat = 20) -> some View { modifier(OceanGlass(radius: radius)) }
}
