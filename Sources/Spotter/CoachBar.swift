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
    private let radius: CGFloat = 14

    var body: some View {
        let thinking = session.phase == .thinking
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        VStack(spacing: 0) {
            switch session.phase {
            case .idle: prompt
            case .thinking: thinkingRow
            case .starter: starterRow
            case .step(let i): step(i)
            case .failed(let message): FailedRow(message: message, size: 13, leading: 14, trailing: 12) { SpotMark().saturation(0).opacity(0.6) }
            }
        }
        .frame(width: 540)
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
        return HStack(spacing: 10) {
            SpotMark()
            GoalField(size: 14, caret: Theme.cyan)
            EditorChip()
            if ready {
                Button { session.start() } label: {
                    HStack(spacing: 6) {
                        Text("Start")
                        Text("↵").font(Theme.mono(13, .semibold))
                    }
                }
                .buttonStyle(SignalButton(primary: true, size: 12, vertical: 5, horizontal: 10, glowing: false))
            } else {
                Keycap("↵")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, ready ? 8 : 12)
        .frame(height: 42)
    }

    private var thinkingRow: some View {
        HStack(spacing: 10) {
            SpotMark(pulsing: true)
            Group {
                if let planner = session.planner {
                    Text("Asking ").foregroundStyle(Theme.paper)
                        + Text(planner).font(Theme.mono(13)).foregroundStyle(Theme.cyan)
                        + Text(" to plan your steps…").foregroundStyle(Theme.slate)
                } else {
                    Text("Planning ").foregroundStyle(Theme.paper)
                        + Text("sample steps").font(Theme.mono(13)).foregroundStyle(Theme.cyan)
                        + Text(" (add an API key in Settings)…").foregroundStyle(Theme.slate)
                }
            }
            .font(Theme.ui(14))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Keycap("esc")
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .frame(height: 42)
    }

    private func step(_ i: Int) -> some View {
        let count = session.steps.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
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
            .padding(.top, 10)
            .padding(.horizontal, 14)

            StepBody(step: session.steps[i], size: 14)
                .padding(.top, 8)
                .padding(.leading, 14)
                .padding(.trailing, 14)

            HStack(spacing: 8) {
                StepStatus()
                Spacer(minLength: 8)
                Button("← Back") { session.back() }
                    .buttonStyle(SignalButton(primary: false, size: 12, vertical: 5, horizontal: 10, glowing: false))
                    .opacity(i == 0 ? 0.4 : 1)
                    .disabled(i == 0)
                Button(i + 1 == count ? "Done" : "Next →") { session.next() }
                    .buttonStyle(SignalButton(primary: true, size: 12, vertical: 5, horizontal: 12, glowing: true))
            }
            .padding(.top, 8)
            .padding(.leading, 14)
            .padding(.trailing, 10)
            .padding(.bottom, 10)
        }
    }
}

extension SignalBar {
    /// The AI wrote a practice file: create it and open it, or carry on without.
    var starterRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                SpotMark()
                StarterText(size: 14)
            }
            .padding(.top, 10)
            .padding(.horizontal, 14)

            HStack(spacing: 8) {
                Spacer()
                Button("Skip") { session.skipStarter() }
                    .buttonStyle(SignalButton(primary: false, size: 12, vertical: 5, horizontal: 10, glowing: false))
                Button { session.createStarter() } label: {
                    HStack(spacing: 6) {
                        Text("Create and open")
                        Text("↵").font(Theme.mono(13, .semibold))
                    }
                }
                .buttonStyle(SignalButton(primary: true, size: 12, vertical: 5, horizontal: 12, glowing: true))
            }
            .padding(.top, 8)
            .padding(.trailing, 10)
            .padding(.bottom, 10)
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
    private let radius: CGFloat = 12

    var body: some View {
        VStack(spacing: 0) {
            switch session.phase {
            case .idle: prompt
            case .thinking:
                thinking
                SweepLine()
            case .starter: starterRow
            case .step(let i): step(i)
            case .failed(let message): FailedRow(message: message, size: 13, leading: 14, trailing: 10) { GlowDot().saturation(0).opacity(0.6) }
            }
        }
        .frame(width: 480)
        .background(GlassBackground())
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.line2, lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 20, y: 12)
    }

    private var prompt: some View {
        HStack(spacing: 10) {
            GlowDot()
            GoalField(size: 13, caret: Theme.mint)
            EditorChip()
            Keycap(session.trimmedGoal.isEmpty ? "↵" : "↵ start")
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(height: 38)
    }

    private var thinking: some View {
        HStack(spacing: 10) {
            GlowDot(pulsing: true)
            Text(session.planner.map { "Asking \($0) to plan a short session…" } ?? "Planning sample steps (add an API key in Settings)…")
                .font(Theme.ui(13))
                .foregroundStyle(Theme.slate)
                .frame(maxWidth: .infinity, alignment: .leading)
            Keycap("esc")
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(height: 37)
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
            .padding(.top, 10)
            .padding(.horizontal, 14)

            StepBody(step: session.steps[i], size: 13)
                .padding(.top, 6)
                .padding(.leading, 14)
                .padding(.trailing, 14)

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
            .padding(10)
        }
    }
}

extension QuietBar {
    var starterRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                GlowDot()
                StarterText(size: 13)
            }
            .padding(.top, 10)
            .padding(.horizontal, 14)

            HStack(spacing: 8) {
                Spacer()
                Button("Skip") { session.skipStarter() }
                    .buttonStyle(QuietButton(primary: false))
                Button("Create and open") { session.createStarter() }
                    .buttonStyle(QuietButton(primary: true))
            }
            .padding(10)
        }
    }
}

private struct QuietButton: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(12, primary ? .semibold : .medium))
            .foregroundStyle(primary ? Theme.ink : Theme.paper)
            .padding(.vertical, 5)
            .padding(.horizontal, primary ? 12 : 10)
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
        .padding(.vertical, 8)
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
        VStack(alignment: .leading, spacing: size * 0.3) {
            Text(stepText(step.text, size: size))
                .lineSpacing(size / 5)
                .fixedSize(horizontal: false, vertical: true)
            if !step.why.isEmpty {
                Text(step.why)
                    .font(Theme.ui(max(size - 2, 11)))
                    .foregroundStyle(Theme.slate)
                    .lineSpacing(2)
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
    @EnvironmentObject var practice: PracticeSettings
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            (Text("Spotter wrote you a practice file: ").foregroundStyle(Theme.paper)
                + Text(PracticeFiles.safeName(session.starter?.filename ?? "")).font(Theme.mono(size - 1)).foregroundStyle(Theme.mint))
                .font(Theme.ui(size))
                .fixedSize(horizontal: false, vertical: true)

            if practice.folder != nil {
                Text("It will go in a new subfolder of \(practice.displayPath) and be \(editors.openTarget.map { "opened in \($0.name)" } ?? "shown in Finder").")
                    .font(Theme.ui(max(size - 2, 11)))
                    .foregroundStyle(Theme.slate)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // First time: the learner says where their practice should live.
                Text(practice.isMissing
                    ? "Spotter can no longer use \(practice.displayPath). Paste that folder’s path again, or another folder’s."
                    : "First, tell Spotter where to keep your practice. " + PracticeSettings.instructions)
                    .font(Theme.ui(max(size - 2, 11)))
                    .foregroundStyle(practice.isMissing ? Theme.amber : Theme.slate)
                    .fixedSize(horizontal: false, vertical: true)
                PracticeFolderField()
                    .padding(.top, 6)
            }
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
