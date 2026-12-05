import SwiftUI

/// The lit screen edge that says Spotter is on. Drawn in a click-through window.
struct EdgeGlowView: View {
    @EnvironmentObject var session: Session
    var cornerRadius: CGFloat = 12

    var body: some View {
        let signal = session.direction == .signal
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        GeometryReader { geo in
            ZStack {
                if signal {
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
                }

                innerGlow(shape, color: Theme.mint.opacity(signal ? 0.30 : 0.10), spread: signal ? 40 : 26)
                innerGlow(shape, color: Theme.cyan.opacity(signal ? 0.14 : 0.05), spread: signal ? 140 : 70)

                shape.strokeBorder(
                    signal
                        ? LinearGradient(
                            stops: [
                                .init(color: Theme.mint, location: 0),
                                .init(color: Theme.cyan, location: 0.55),
                                .init(color: Theme.mint, location: 1),
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing)
                        : LinearGradient(
                            colors: [Theme.mint.opacity(0.6), Theme.cyan.opacity(0.6)],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: signal ? 3 : 1.5
                )
            }
        }
        .clipShape(shape)
        .allowsHitTesting(false)
        .animation(Theme.calm(0.42), value: session.direction)
        .animation(Theme.calm(0.5), value: session.celebrating)
        .animation(Theme.calm(0.42), value: session.mode)
    }

    /// Stand-in for CSS `box-shadow: inset 0 0 <spread> <color>`.
    private func innerGlow(_ shape: RoundedRectangle, color: Color, spread: CGFloat) -> some View {
        shape
            .stroke(color, lineWidth: spread)
            .blur(radius: spread / 2)
    }
}
