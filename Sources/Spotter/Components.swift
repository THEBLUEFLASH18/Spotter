import AppKit
import SwiftUI

private struct SnapshotKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True when rendering still images, where AppKit-backed views can't draw.
    var isSnapshot: Bool {
        get { self[SnapshotKey.self] }
        set { self[SnapshotKey.self] = newValue }
    }
}

/// Small bordered key hint, e.g. ↵ or esc.
struct Keycap: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(Theme.mono(11, .medium))
            .foregroundStyle(Theme.slate)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.line2, lineWidth: 1))
    }
}

/// Opacity and scale breathing, used while thinking.
struct Pulse: ViewModifier {
    let active: Bool
    let period: Double
    @State private var on = false

    func body(content: Content) -> some View {
        content
            .opacity(active ? (on ? 1 : 0.35) : 1)
            .scaleEffect(active ? (on ? 1 : 0.8) : 1)
            .onAppear {
                guard active else { return }
                withAnimation(Theme.calm(period / 2).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

/// The Spot mark, a gradient ring around a mint core.
struct SpotMark: View {
    var pulsing = false

    var body: some View {
        ZStack {
            Circle().strokeBorder(Theme.glowDiagonal, lineWidth: 2)
            Circle()
                .fill(Theme.mint)
                .frame(width: 10, height: 10)
                .shadow(color: Theme.mint.opacity(0.8), radius: 4)
        }
        .frame(width: 24, height: 24)
        .modifier(Pulse(active: pulsing, period: 1.2))
    }
}

/// Thinking: the bar's stroke spins.
struct SpinRing: View {
    let cornerRadius: CGFloat

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.2) / 2.2
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    AngularGradient(
                        stops: [
                            .init(color: Theme.mint, location: 0),
                            .init(color: Theme.cyan, location: 0.25),
                            .init(color: Theme.cyan.opacity(0), location: 0.45),
                            .init(color: Theme.mint.opacity(0), location: 0.75),
                            .init(color: Theme.mint, location: 1),
                        ],
                        center: .center,
                        angle: .degrees(360 * t)
                    ),
                    lineWidth: 1.5
                )
        }
        .allowsHitTesting(false)
    }
}

/// Step copy with `inline code` picked out in mono.
func stepText(_ source: String, size: CGFloat) -> AttributedString {
    var out = AttributedString()
    for (i, part) in source.components(separatedBy: "`").enumerated() {
        var run = AttributedString(part)
        if i % 2 == 1 {
            run.font = Theme.mono(size - 1)
            run.foregroundColor = Theme.mint
        } else {
            run.font = Theme.ui(size)
            run.foregroundColor = Theme.paper
        }
        out += run
    }
    return out
}

/// The goal input. Falls back to plain text for still renders.
struct GoalField: View {
    @EnvironmentObject var session: Session
    @Environment(\.isSnapshot) private var isSnapshot
    @FocusState private var focused: Bool
    let size: CGFloat
    let caret: Color

    private let placeholder = "What do you want to practice?"

    var body: some View {
        Group {
            if isSnapshot {
                Text(session.goal.isEmpty ? placeholder : session.goal)
                    .foregroundStyle(session.goal.isEmpty ? Theme.slate : Theme.paper)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("", text: $session.goal, prompt: Text(placeholder).foregroundStyle(Theme.slate))
                    .textFieldStyle(.plain)
                    .foregroundStyle(Theme.paper)
                    .tint(caret)
                    .focused($focused)
                    .onSubmit { session.start() }
                    .onAppear { focused = true }
                    .onChange(of: session.focusTick) { focused = true }
            }
        }
        .font(Theme.ui(size))
        .lineLimit(1)
    }
}
