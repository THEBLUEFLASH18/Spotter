import SwiftUI

/// The floating coach bar.
struct CoachBar: View {
    @EnvironmentObject var session: Session

    var body: some View {
        Group {
            switch session.direction {
            case .signal: SignalBar()
            case .quiet: QuietBar()
            }
        }
        .animation(Theme.calm(0.22), value: session.phase)
    }
}

struct SignalBar: View {
    @EnvironmentObject var session: Session
    private let radius: CGFloat = 20

    var body: some View {
        let thinking = session.phase == .thinking
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        VStack(spacing: 0) {
            switch session.phase {
            case .idle: prompt
            case .thinking: thinkingRow
            case .step(let i): step(i)
            }
        }
        .frame(width: 720)
        .background(Theme.signalSurface, in: shape)
        .overlay {
            if thinking {
                shape.strokeBorder(Theme.line2, lineWidth: 1)
                SpinRing(cornerRadius: radius)
            } else {
                shape.strokeBorder(Theme.glow, lineWidth: 1)
            }
        }
        .shadow(color: Theme.mint.opacity(thinking ? 0.16 : 0.22), radius: 18)
        .shadow(color: Theme.cyan.opacity(thinking ? 0.10 : 0.12), radius: 40)
        .shadow(color: .black.opacity(0.5), radius: 25, y: 20)
    }

    private var prompt: some View {
        let ready = !session.trimmedGoal.isEmpty
        return HStack(spacing: 14) {
            SpotMark()
            GoalField(size: 17, caret: Theme.cyan)
            if ready {
                Button { session.start() } label: {
                    HStack(spacing: 6) {
                        Text("Start")
                        Text("↵").font(Theme.mono(13, .semibold))
                    }
                }
                .buttonStyle(SignalButton(primary: true, size: 13, vertical: 8, horizontal: 14, glowing: false))
            } else {
                Keycap("↵")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, ready ? 12 : 16)
        .frame(height: 58)
    }

    private var thinkingRow: some View {
        HStack(spacing: 14) {
            SpotMark(pulsing: true)
            (Text("Reading ").foregroundStyle(Theme.paper)
                + Text("your code").font(Theme.mono(15)).foregroundStyle(Theme.cyan)
                + Text(" and planning your steps…").foregroundStyle(Theme.slate))
                .font(Theme.ui(17))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Keycap("esc")
        }
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .frame(height: 58)
    }

    private func step(_ i: Int) -> some View {
        let count = session.steps.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                SpotMark()
                (Text(String(format: "%02d", i + 1)).foregroundStyle(Theme.paper)
                    + Text(String(format: "/%02d", count)).foregroundStyle(Theme.slate2))
                    .font(Theme.mono(13, .semibold))
                HStack(spacing: 4) {
                    ForEach(0..<count, id: \.self) { n in
                        if n <= i {
                            Capsule().fill(Theme.glow).shadow(color: Theme.mint.opacity(0.5), radius: 4)
                        } else {
                            Capsule().fill(Theme.ink4)
                        }
                    }
                }
                .frame(height: 3)
            }
            .padding(.top, 16)
            .padding(.horizontal, 18)

            Text(stepText(session.steps[i], size: 18))
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
                .padding(.leading, 56)
                .padding(.trailing, 22)

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Keycap("←")
                    Keycap("→")
                    Text("to move").font(Theme.ui(12)).foregroundStyle(Theme.slate2)
                }
                Spacer()
                Button("← Back") { session.back() }
                    .buttonStyle(SignalButton(primary: false, size: 14, vertical: 9, horizontal: 16, glowing: false))
                    .opacity(i == 0 ? 0.4 : 1)
                    .disabled(i == 0)
                Button(i + 1 == count ? "Done" : "Next →") { session.next() }
                    .buttonStyle(SignalButton(primary: true, size: 14, vertical: 9, horizontal: 18, glowing: true))
            }
            .padding(.top, 18)
            .padding(.leading, 56)
            .padding(.trailing, 16)
            .padding(.bottom, 16)
        }
    }
}

private struct SignalButton: ButtonStyle {
    let primary: Bool
    let size: CGFloat
    let vertical: CGFloat
    let horizontal: CGFloat
    let glowing: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .font(Theme.ui(size, primary ? .semibold : .medium))
            .foregroundStyle(primary ? Theme.ink : Theme.paper)
            .padding(.vertical, vertical)
            .padding(.horizontal, horizontal)
            .background {
                if primary { shape.fill(Theme.glow) } else { shape.fill(Theme.ink3) }
            }
            .overlay(shape.strokeBorder(primary ? Color.clear : Theme.line2, lineWidth: 1))
            .shadow(color: glowing ? Theme.mint.opacity(0.35) : .clear, radius: 10)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

// MARK: - Quiet

struct QuietBar: View {
    @EnvironmentObject var session: Session
    private let radius: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            switch session.phase {
            case .idle: prompt
            case .thinking:
                thinking
                SweepLine()
            case .step(let i): step(i)
            }
        }
        .frame(width: 600)
        .background(GlassBackground())
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.line2, lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 20, y: 12)
    }

    private var prompt: some View {
        HStack(spacing: 12) {
            GlowDot()
            GoalField(size: 15, caret: Theme.mint)
            Keycap(session.trimmedGoal.isEmpty ? "↵" : "↵ start")
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .frame(height: 48)
    }

    private var thinking: some View {
        HStack(spacing: 12) {
            GlowDot(pulsing: true)
            Text("Planning a short session…")
                .font(Theme.ui(15))
                .foregroundStyle(Theme.slate)
                .frame(maxWidth: .infinity, alignment: .leading)
            Keycap("esc")
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .frame(height: 47)
    }

    private func step(_ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                GlowDot()
                Text("STEP \(i + 1) OF \(session.steps.count)")
                    .font(Theme.mono(11, .medium))
                    .tracking(0.88)
                    .foregroundStyle(Theme.slate)
                Spacer(minLength: 12)
                Text(session.goal)
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.slate2)
                    .lineLimit(1)
            }
            .padding(.top, 14)
            .padding(.horizontal, 18)

            Text(stepText(session.steps[i], size: 15))
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                .padding(.leading, 36)
                .padding(.trailing, 18)

            HStack(spacing: 8) {
                Spacer()
                Button("Back") { session.back() }
                    .buttonStyle(QuietButton(primary: false))
                    .opacity(i == 0 ? 0.4 : 1)
                    .disabled(i == 0)
                Button(i + 1 == session.steps.count ? "Done" : "Next") { session.next() }
                    .buttonStyle(QuietButton(primary: true))
            }
            .padding(14)
        }
    }
}

private struct QuietButton: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(13, primary ? .semibold : .medium))
            .foregroundStyle(primary ? Theme.ink : Theme.paper)
            .padding(.vertical, 7)
            .padding(.horizontal, primary ? 16 : 14)
            .background(primary ? Theme.paper : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(primary ? Color.clear : Theme.line2, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}
