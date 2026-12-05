import SwiftUI

/// The highlight box (and, if chosen, the arrow) drawn over the learner's screen, in the click-through
/// overlay window.
struct PointerView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var extras: ExtrasSettings

    var body: some View {
        GeometryReader { geo in
            if let target = session.pointer {
                let box = HighlightBox.frame(for: target.rect, in: geo.size)
                PointerMark(box: box, label: target.label, bounds: geo.size,
                            style: extras.pointerStyle, colour: extras.pointerColour.fixed)
                    .id("\(target.rect) \(target.label) \(session.accentKey) \(extras.pointerStyle.rawValue) \(extras.pointerColour.rawValue)")
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(Theme.calm(0.3), value: session.pointer)
    }
}

/// Where the highlight box and its name tag go.
enum HighlightBox {
    /// The box in points: the target with a little room around it, never smaller than is easy to see and
    /// never past the edge of the screen.
    static func frame(for rect: CGRect, in bounds: CGSize, padding: CGFloat = 5, smallest: CGFloat = 22) -> CGRect {
        var box = CGRect(x: rect.minX * bounds.width, y: rect.minY * bounds.height,
                         width: rect.width * bounds.width, height: rect.height * bounds.height)
            .standardized.insetBy(dx: -padding, dy: -padding)
        if box.width < smallest { box = box.insetBy(dx: (box.width - smallest) / 2, dy: 0) }
        if box.height < smallest { box = box.insetBy(dx: 0, dy: (box.height - smallest) / 2) }
        let screen = CGRect(origin: .zero, size: bounds).insetBy(dx: 2, dy: 2)
        guard screen.width > 0, screen.height > 0 else { return box }
        // Clip one side to the screen; if that leaves less than the smallest size, grow back in from the edge.
        func fit(_ low: CGFloat, _ high: CGFloat, _ screenLow: CGFloat, _ screenHigh: CGFloat) -> (CGFloat, CGFloat) {
            let start = max(low, screenLow), end = min(high, screenHigh)
            let need = min(smallest, screenHigh - screenLow)
            if end - start >= need { return (start, end - start) }
            return (min(max(start, screenLow), screenHigh - need), need)
        }
        let (x, width) = fit(box.minX, box.maxX, screen.minX, screen.maxX)
        let (y, height) = fit(box.minY, box.maxY, screen.minY, screen.maxY)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// The top-left corner of the name tag: sitting on the box's top-left corner, or under the box when
    /// there is no room above, and pulled back inside the screen when it would run off an edge.
    static func tagOrigin(box: CGRect, tag: CGSize, bounds: CGSize, gap: CGFloat = 6, margin: CGFloat = 6) -> CGPoint {
        var y = box.minY - gap - tag.height
        if y < margin { y = box.maxY + gap }
        if y + tag.height > bounds.height - margin { y = max(margin, box.minY + gap) }
        let x = min(max(box.minX, margin), max(margin, bounds.width - margin - tag.width))
        return CGPoint(x: x, y: y)
    }
}

private struct PointerMark: View {
    let box: CGRect
    let label: String
    let bounds: CGSize
    let style: PointerStyle
    /// A fixed colour, or nil to use the mode's colours.
    let colour: Color?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    @State private var tagSize = CGSize(width: 120, height: 26)

    private var line: AnyShapeStyle { colour.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Theme.glowDiagonal) }
    private var tint: Color { colour ?? Theme.mint }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)

        ZStack(alignment: .topLeading) {
            // A soft ring that breathes out from the box, to catch the eye.
            shape
                .stroke(tint.opacity(pulse ? 0 : 0.55), lineWidth: 3)
                .frame(width: box.width, height: box.height)
                .scaleEffect(x: pulse ? 1 + 16 / max(box.width, 1) : 1, y: pulse ? 1 + 16 / max(box.height, 1) : 1)
                .offset(x: box.minX, y: box.minY)

            // The box itself: a dark outline under the colour so it shows on light and dark screens alike.
            shape
                .strokeBorder(line, lineWidth: 2.5)
                .background(shape.fill(tint.opacity(0.10)))
                .background(shape.stroke(.black.opacity(0.55), lineWidth: 1).padding(-1))
                .shadow(color: tint.opacity(0.75), radius: 9)
                .frame(width: box.width, height: box.height)
                .offset(x: box.minX, y: box.minY)

            if style == .arrow {
                let geometry = ArrowGeometry(box: box, bounds: bounds)
                // Arrow, bobbing gently toward the target.
                ArrowShape(from: geometry.tail, to: geometry.tip)
                    .stroke(line, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                    .shadow(color: tint.opacity(0.8), radius: 8)
                    .offset(x: geometry.direction.dx * (pulse || reduceMotion ? 0 : -10),
                            y: geometry.direction.dy * (pulse || reduceMotion ? 0 : -10))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulse)
                if !label.isEmpty { tag.position(geometry.labelCentre) }
            } else if !label.isEmpty {
                let origin = HighlightBox.tagOrigin(box: box, tag: tagSize, bounds: bounds)
                tag.offset(x: origin.x, y: origin.y)
            }
        }
        .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
        }
    }

    /// The name of the target, on a chip in the box's colour.
    private var tag: some View {
        Text(label)
            .font(Theme.ui(13, .semibold))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .padding(.vertical, 4)
            .padding(.horizontal, 9)
            .background(line, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .shadow(color: .black.opacity(0.5), radius: 5, y: 2)
            .fixedSize()
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { tagSize = proxy.size }
                    .onChange(of: proxy.size) { _, size in tagSize = size }
            })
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
