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
            case .starter: starterRow
            case .step(let i): step(i)
            case .failed(let message): FailedRow(message: message, size: 15, leading: 18, trailing: 16) { SpotMark().saturation(0).opacity(0.6) }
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
            EditorChip()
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
            Group {
                if let planner = session.planner {
                    Text("Asking ").foregroundStyle(Theme.paper)
                        + Text(planner).font(Theme.mono(15)).foregroundStyle(Theme.cyan)
                        + Text(" to plan your steps…").foregroundStyle(Theme.slate)
                } else {
                    Text("Planning ").foregroundStyle(Theme.paper)
                        + Text("sample steps").font(Theme.mono(15)).foregroundStyle(Theme.cyan)
                        + Text(" (add an API key in Settings)…").foregroundStyle(Theme.slate)
                }
            }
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

            StepBody(step: session.steps[i], size: 18)
                .padding(.top, 14)
                .padding(.leading, 56)
                .padding(.trailing, 22)

            HStack(spacing: 10) {
                StepStatus()
                Spacer(minLength: 8)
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

extension SignalBar {
    /// The AI wrote a practice file: create it and open it, or carry on without.
    var starterRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                SpotMark()
                StarterText(size: 17)
            }
            .padding(.top, 16)
            .padding(.horizontal, 18)

            HStack(spacing: 10) {
                Spacer()
                Button("Skip") { session.skipStarter() }
                    .buttonStyle(SignalButton(primary: false, size: 14, vertical: 9, horizontal: 16, glowing: false))
                Button { session.createStarter() } label: {
                    HStack(spacing: 6) {
                        Text("Create and open")
                        Text("↵").font(Theme.mono(13, .semibold))
                    }
                }
                .buttonStyle(SignalButton(primary: true, size: 14, vertical: 9, horizontal: 18, glowing: true))
            }
            .padding(.top, 16)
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
            case .starter: starterRow
            case .step(let i): step(i)
            case .failed(let message): FailedRow(message: message, size: 14, leading: 18, trailing: 14) { GlowDot().saturation(0).opacity(0.6) }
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
            EditorChip()
            Keycap(session.trimmedGoal.isEmpty ? "↵" : "↵ start")
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .frame(height: 48)
    }

    private var thinking: some View {
        HStack(spacing: 12) {
            GlowDot(pulsing: true)
            Text(session.planner.map { "Asking \($0) to plan a short session…" } ?? "Planning sample steps (add an API key in Settings)…")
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

            StepBody(step: session.steps[i], size: 15)
                .padding(.top, 10)
                .padding(.leading, 36)
                .padding(.trailing, 18)

            HStack(spacing: 8) {
                StepStatus()
                Spacer(minLength: 8)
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

extension QuietBar {
    var starterRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                GlowDot()
                StarterText(size: 15)
            }
            .padding(.top, 14)
            .padding(.horizontal, 18)

            HStack(spacing: 8) {
                Spacer()
                Button("Skip") { session.skipStarter() }
                    .buttonStyle(QuietButton(primary: false))
                Button("Create and open") { session.createStarter() }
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

// MARK: - Shared

/// Shown when the AI request fails: what went wrong, and how to retry or leave.
struct FailedRow<Mark: View>: View {
    let message: String
    let size: CGFloat
    let leading: CGFloat
    let trailing: CGFloat
    @ViewBuilder var mark: Mark

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            mark
            VStack(alignment: .leading, spacing: 3) {
                Text("Couldn’t plan that session")
                    .font(Theme.ui(size, .semibold))
                    .foregroundStyle(Theme.rose)
                Text(message)
                    .font(Theme.ui(size - 2))
                    .foregroundStyle(Theme.slate)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Keycap("↵ retry")
            Keycap("esc")
        }
        .padding(.leading, leading)
        .padding(.trailing, trailing)
        .padding(.vertical, 12)
    }
}

/// Names the editor Spotter is coaching in, when it knows one.
struct EditorChip: View {
    @EnvironmentObject var editors: EditorSettings

    var body: some View {
        if let name = editors.currentName {
            Text(name)
                .font(Theme.mono(11, .medium))
                .foregroundStyle(Theme.slate2)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel("Editor: \(name)")
        }
    }
}

/// A step: what to do, and underneath it the idea behind it.
struct StepBody: View {
    let step: Planner.Step
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.45) {
            Text(stepText(step.text, size: size))
                .lineSpacing(size / 3)
                .fixedSize(horizontal: false, vertical: true)
            if !step.why.isEmpty {
                Text(step.why)
                    .font(Theme.ui(size - 4))
                    .foregroundStyle(Theme.slate)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Says what the practice file is and where it will go.
struct StarterText: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var editors: EditorSettings
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            (Text("Spotter wrote you a practice file: ").foregroundStyle(Theme.paper)
                + Text(PracticeFiles.safeName(session.starter?.filename ?? "")).font(Theme.mono(size - 1)).foregroundStyle(Theme.mint))
                .font(Theme.ui(size))
                .fixedSize(horizontal: false, vertical: true)
            Text("It will be saved in the “Spotter Practice” folder in your home folder and \(editors.openTarget.map { "opened in \($0.name)" } ?? "shown in Finder").")
                .font(Theme.ui(size - 4))
                .foregroundStyle(Theme.slate)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Under a step: what the pointer is doing, or the shortcuts for moving on from another app.
struct StepStatus: View {
    @EnvironmentObject var session: Session

    var body: some View {
        HStack(spacing: 6) {
            switch session.pointing {
            case .off:
                Keycap("⌃")
                Keycap("⌥")
                Keycap("N")
                Text("next, from any app").foregroundStyle(Theme.slate2)
            case .looking:
                Circle().fill(Theme.cyan).frame(width: 6, height: 6).modifier(Pulse(active: true, period: 1.2))
                Text("Looking at your screen…").foregroundStyle(Theme.slate)
            case .found(let label):
                Circle().fill(Theme.mint).frame(width: 6, height: 6)
                Text("Pointing at \(label)").foregroundStyle(Theme.slate).lineLimit(1)
                again
            case .nothing:
                Circle().fill(Theme.slate2).frame(width: 6, height: 6)
                Text("Nothing to point at for this step").foregroundStyle(Theme.slate2).lineLimit(1)
                again
            case .failed(let message):
                Circle().fill(Theme.rose).frame(width: 6, height: 6)
                Text(message).foregroundStyle(Theme.rose).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                again
            }
        }
        .font(Theme.ui(12))
    }

    private var again: some View {
        Button("Look again") { session.point() }
            .buttonStyle(.plain)
            .font(Theme.ui(12, .medium))
            .foregroundStyle(Theme.cyan)
            .help("Take a fresh look at the screen (Control-Option-P)")
    }
}
