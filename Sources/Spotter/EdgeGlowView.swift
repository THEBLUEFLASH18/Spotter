import SwiftUI

/// The lit screen edge that says Spotter is on. Drawn in a click-through window.
struct EdgeGlowView: View {
    var cornerRadius: CGFloat = 12

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        GeometryReader { geo in
            ZStack {
                // Bloom under the notch.
                EllipticalGradient(
                    stops: [
                        .init(color: Theme.mint.opacity(0.16), location: 0),
                        .init(color: Theme.cyan.opacity(0.06), location: 0.6),
                        .init(color: .clear, location: 1),
                    ]
                )
                .frame(width: 900, height: 360)
                .position(x: geo.size.width / 2, y: 0)

                innerGlow(shape, color: Theme.mint.opacity(0.30), spread: 40)
                innerGlow(shape, color: Theme.cyan.opacity(0.14), spread: 140)

                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Theme.mint, location: 0),
                            .init(color: Theme.cyan, location: 0.55),
                            .init(color: Theme.mint, location: 1),
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 3
                )
            }
        }
        .clipShape(shape)
        .allowsHitTesting(false)
    }

    /// Stand-in for CSS `box-shadow: inset 0 0 <spread> <color>`.
    private func innerGlow(_ shape: RoundedRectangle, color: Color, spread: CGFloat) -> some View {
        shape
            .stroke(color, lineWidth: spread)
            .blur(radius: spread / 2)
    }
}
