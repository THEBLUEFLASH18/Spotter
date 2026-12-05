import SwiftUI

/// The arrow and highlight box drawn over the learner's screen, in the click-through overlay window.
struct PointerView: View {
    @EnvironmentObject var session: Session

    var body: some View {
        GeometryReader { geo in
            if let target = session.pointer {
                let box = CGRect(
                    x: target.rect.minX * geo.size.width, y: target.rect.minY * geo.size.height,
                    width: target.rect.width * geo.size.width, height: target.rect.height * geo.size.height
                ).insetBy(dx: -6, dy: -6)
                PointerMark(box: box, label: target.label, bounds: geo.size)
                    .id("\(target.rect) \(target.label) \(session.accentKey)")
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(Theme.calm(0.3), value: session.pointer)
    }
}

private struct PointerMark: View {
    let box: CGRect
    let label: String
    let bounds: CGSize
    @State private var nudge = false

    var body: some View {
        let geometry = ArrowGeometry(box: box, bounds: bounds)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        ZStack(alignment: .topLeading) {
            // Highlight around the target.
            shape
                .strokeBorder(Theme.glowDiagonal, lineWidth: 2.5)
                .background(shape.fill(Theme.mint.opacity(0.08)))
                .shadow(color: Theme.mint.opacity(0.7), radius: 10)
                .frame(width: box.width, height: box.height)
                .offset(x: box.minX, y: box.minY)

            // Arrow, bobbing gently toward the target.
            ArrowShape(from: geometry.tail, to: geometry.tip)
                .stroke(Theme.glow, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                .shadow(color: Theme.mint.opacity(0.8), radius: 8)
                .offset(x: geometry.direction.dx * (nudge ? 0 : -10), y: geometry.direction.dy * (nudge ? 0 : -10))

            if !label.isEmpty {
                Text(label)
                    .font(Theme.ui(13, .semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 10)
                    .background(Theme.glow, in: Capsule())
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
                    .fixedSize()
                    .position(geometry.labelCentre)
            }
        }
        .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { nudge = true }
        }
    }
}

/// Where the arrow starts and ends: it comes from the side of the box that faces the middle of the screen,
/// so it never runs off an edge.
struct ArrowGeometry {
    let tail: CGPoint
    let tip: CGPoint
    let direction: CGVector
    let labelCentre: CGPoint

    init(box: CGRect, bounds: CGSize, length: CGFloat = 110, gap: CGFloat = 10) {
        let centre = CGPoint(x: bounds.width / 2, y: bounds.height / 2)
        let target = CGPoint(x: box.midX, y: box.midY)
        var dx = target.x - centre.x, dy = target.y - centre.y
        // A target in the very middle gets an arrow from above-left.
        if abs(dx) < 1 && abs(dy) < 1 { dx = 1; dy = 1 }
        let distance = (dx * dx + dy * dy).squareRoot()
        let unit = CGVector(dx: dx / distance, dy: dy / distance)

        // Step back from the box centre until just outside the box.
        let reachX = unit.dx == 0 ? CGFloat.infinity : (box.width / 2) / abs(unit.dx)
        let reachY = unit.dy == 0 ? CGFloat.infinity : (box.height / 2) / abs(unit.dy)
        let reach = min(reachX, reachY) + gap

        let tipPoint = CGPoint(x: target.x - unit.dx * reach, y: target.y - unit.dy * reach)
        let tailPoint = CGPoint(x: tipPoint.x - unit.dx * length, y: tipPoint.y - unit.dy * length)
        let labelPoint = CGPoint(x: tailPoint.x - unit.dx * 26, y: tailPoint.y - unit.dy * 22)

        func clamp(_ p: CGPoint, _ margin: CGFloat) -> CGPoint {
            CGPoint(x: min(max(p.x, margin), max(bounds.width - margin, margin)),
                    y: min(max(p.y, margin), max(bounds.height - margin, margin)))
        }
        tip = tipPoint
        tail = clamp(tailPoint, 24)
        direction = unit
        labelCentre = clamp(labelPoint, 70)
    }
}

/// A straight shaft with a two-stroke head.
private struct ArrowShape: Shape {
    let from: CGPoint
    let to: CGPoint

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: from)
        path.addLine(to: to)
        let angle = atan2(to.y - from.y, to.x - from.x)
        let head: CGFloat = 18, spread: CGFloat = .pi / 6
        for side in [-1.0, 1.0] {
            path.move(to: to)
            path.addLine(to: CGPoint(
                x: to.x - head * cos(angle + CGFloat(side) * spread),
                y: to.y - head * sin(angle + CGFloat(side) * spread)))
        }
        return path
    }
}
