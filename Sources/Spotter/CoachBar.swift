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
        // Rebuild when the glow colour changes: several pieces read it without watching the session.
        .id(session.accentKey)
        .animation(Theme.calm(0.22), value: session.phase)
        .animation(Theme.calm(0.5), value: session.celebrating)
    }
}

struct SignalBar: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var extras: ExtrasSettings
    private let radius: CGFloat = 14
    static let defaultWidth: Double = 540

    var body: some View {
        let thinking = session.phase == .thinking
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        VStack(spacing: 0) {
            switch session.phase {
            case .idle: idle
            case .thinking: thinkingRow
            case .starter: starterRow
            case .step(let i): step(i)
            case .failed(let message): FailedRow(message: message, size: 13, leading: 14, trailing: 12) { SpotMark().saturation(0).opacity(0.6) }
            }
        }
        .frame(width: CGFloat(extras.barWidth ?? SignalBar.defaultWidth))
        // Drag the bar anywhere by its background; its right edge resizes it.
        .background(WindowDragArea())
        .background(Theme.signalSurface, in: shape)
        .overlay(alignment: .trailing) { ResizeGrip(defaultWidth: SignalBar.defaultWidth) }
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

    /// The field, and under it the choice of how much to teach.
    private var idle: some View {
        VStack(spacing: 0) {
            prompt
            if let saved = session.resumable { ResumeRow(saved: saved) }
            ModePicker()
                .padding(.horizontal, 12)
                .padding(.bottom, 9)
        }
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
                .allowsHitTesting(false) // so a press on the text drags the bar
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
                Button(session.nextLabel(arrow: true)) { session.next() }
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
    @EnvironmentObject var extras: ExtrasSettings
    static let defaultWidth: Double = 480
    private let radius: CGFloat = 12

    var body: some View {
        VStack(spacing: 0) {
            switch session.phase {
            case .idle: idle
            case .thinking:
                thinking
                SweepLine()
            case .starter: starterRow
            case .step(let i): step(i)
            case .failed(let message): FailedRow(message: message, size: 13, leading: 14, trailing: 10) { GlowDot().saturation(0).opacity(0.6) }
            }
        }
        .frame(width: CGFloat(extras.barWidth ?? QuietBar.defaultWidth))
        .background(WindowDragArea())
        .background(GlassBackground())
        .overlay(alignment: .trailing) { ResizeGrip(defaultWidth: QuietBar.defaultWidth) }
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

    private var idle: some View {
        VStack(spacing: 0) {
            prompt
            if let saved = session.resumable { ResumeRow(saved: saved) }
            ModePicker()
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
        }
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
                .allowsHitTesting(false)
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
                Button(session.nextLabel(arrow: false)) { session.next() }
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
                if ["vscode", "cursor", "windsurf"].contains(editors.currentID ?? "") {
                    // In Restricted Mode the editor switches extensions off, comment colours included.
                    Text("The first time, your editor will ask whether you trust this folder. Say yes: until you do, it keeps extensions off, so comments have no colour. You only do this once.")
                        .font(Theme.ui(11))
                        .foregroundStyle(Theme.slate)
                        .fixedSize(horizontal: false, vertical: true)
                }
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

/// Under a step: what the AI made of the learner's work, and what the pointer is doing.
struct StepStatus: View {
    @EnvironmentObject var session: Session

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            switch session.review {
            case .checking:
                line(Theme.cyan, pulsing: true) {
                    Text("Checking your work…").foregroundStyle(Theme.slate)
                }
            case .needsWork(let message):
                line(Theme.amber) {
                    Text(stepText(message, size: 12, colour: Theme.amber)).fixedSize(horizontal: false, vertical: true)
                }
                link("Check again") { session.checkAgain() }
            case .passed(let message):
                line(Theme.mint) {
                    Text(stepText("✓ " + message, size: 12, colour: Theme.slate)).fixedSize(horizontal: false, vertical: true)
                }
            case .unchecked(let message):
                line(Theme.amber) {
                    Text(message).foregroundStyle(Theme.amber).fixedSize(horizontal: false, vertical: true)
                }
                link("Check again") { session.checkAgain() }
            case .none:
                if let praise = session.praise, !praise.isEmpty {
                    line(Theme.mint) {
                        Text(stepText("✓ " + praise, size: 12, colour: Theme.slate)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let note = session.note {
                    line(Theme.slate2) {
                        Text(note).foregroundStyle(Theme.slate).fixedSize(horizontal: false, vertical: true)
                    }
                }
                pointing
                if session.offersVideo { video }
            }
        }
        .font(Theme.ui(12))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Show me a video": finds a YouTube explanation of this step and opens it at the right moment.
    @ViewBuilder
    private var video: some View {
        switch session.video {
        case .idle:
            link("▶ Show me a video") { session.findVideo() }
        case .searching:
            line(Theme.cyan, pulsing: true) { Text("Finding a video and the right moment in it…").foregroundStyle(Theme.slate) }
        case .playing(let message):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                line(Theme.mint) {
                    Text("▶ " + message).foregroundStyle(Theme.slate).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                link("Another") { session.findVideo() }
            }
        case .failed(let message):
            line(Theme.rose) {
                Text(message).foregroundStyle(Theme.rose).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            link("Try again") { session.findVideo() }
        }
    }

    @ViewBuilder
    private var pointing: some View {
        switch session.pointing {
        case .off:
            // Nothing else to say: show the shortcut, unless there is praise above it already.
            if session.praise == nil, session.note == nil {
                HStack(spacing: 6) {
                    Keycap("⌃")
                    Keycap("⌥")
                    Keycap("N")
                    Text("next, from any app").foregroundStyle(Theme.slate2)
                }
            }
        case .looking:
            line(Theme.cyan, pulsing: true) { Text("Looking at your screen…").foregroundStyle(Theme.slate) }
        case .found(let label):
            HStack(spacing: 6) {
                line(Theme.mint) { Text("Pointing at \(label)").foregroundStyle(Theme.slate).lineLimit(1) }
                link("Look again") { session.point(force: true) }
            }
        case .skipped:
            HStack(spacing: 6) {
                line(Theme.slate2) { Text("Nothing to find on screen for this step").foregroundStyle(Theme.slate2).lineLimit(1) }
                link("Look anyway") { session.point(force: true) }
            }
        case .nothing:
            HStack(spacing: 6) {
                line(Theme.slate2) { Text("Nothing to point at for this step").foregroundStyle(Theme.slate2).lineLimit(1) }
                link("Look again") { session.point(force: true) }
            }
        case .failed(let message):
            line(Theme.rose) {
                Text(message).foregroundStyle(Theme.rose).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            link("Look again") { session.point(force: true) }
        }
    }

    private func line<Content: View>(_ colour: Color, pulsing: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle().fill(colour).frame(width: 6, height: 6)
                .modifier(Pulse(active: pulsing, period: 1.2))
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
            content()
        }
        .allowsHitTesting(false)
    }

    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(Theme.ui(12, .medium))
            .foregroundStyle(Theme.cyan)
    }
}

/// Learn, Rebuild or Practice: how much Spotter teaches before it asks. Each has its own colour.
struct ModePicker: View {
    @EnvironmentObject var session: Session

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(Mode.allCases.enumerated()), id: \.element) { index, mode in
                let selected = mode == session.mode
                Button { session.mode = mode } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(LinearGradient(colors: [mode.accent.primary, mode.accent.secondary], startPoint: .leading, endPoint: .trailing))
                            .frame(width: 7, height: 7)
                        Text(mode.title)
                            .font(Theme.ui(11, selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Theme.paper : Theme.slate)
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 8)
                    .background(selected ? Theme.ink3 : Color.clear, in: Capsule())
                    .overlay(Capsule().strokeBorder(selected ? mode.accent.primary.opacity(0.7) : Theme.line, lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("\(mode.blurb) (Command-\(index + 1))")
                .accessibilityLabel("\(mode.title) mode. \(mode.blurb)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Text(session.mode.blurb)
                .font(Theme.ui(11))
                .foregroundStyle(Theme.slate2)
                .lineLimit(1)
                .padding(.leading, 4)
            Spacer(minLength: 0)
        }
    }
}

/// A thin handle on the bar's right edge: drag to make the bar wider or narrower, double-click to reset.
struct ResizeGrip: View {
    @EnvironmentObject var extras: ExtrasSettings
    let defaultWidth: Double
    @State private var startWidth: Double?
    @State private var hovering = false

    var body: some View {
        Capsule()
            .fill(Theme.slate.opacity(hovering || startWidth != nil ? 0.9 : 0.35))
            .frame(width: 3, height: 18)
            .frame(width: 12)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { value in
                        let base = startWidth ?? (extras.barWidth ?? defaultWidth)
                        startWidth = base
                        // The bar stays centred, so it grows on both sides at once.
                        let wanted = base + 2 * Double(value.translation.width)
                        extras.barWidth = min(max(wanted, ExtrasSettings.barWidths.lowerBound), ExtrasSettings.barWidths.upperBound)
                    }
                    .onEnded { _ in startWidth = nil }
            )
            .onTapGesture(count: 2) { extras.barWidth = nil }
            .help("Drag to resize the bar. Double-click to go back to its usual width.")
            .accessibilityLabel("Resize the bar")
    }
}

/// Shown at the prompt when a session was left unfinished: carry on with it, or start fresh.
struct ResumeRow: View {
    @EnvironmentObject var session: Session
    let saved: SavedSession

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Pick up where you left off")
                    .font(Theme.ui(12, .semibold))
                    .foregroundStyle(Theme.paper)
                HStack(spacing: 0) {
                    // A long goal is cut at its end; the step count and age always stay readable.
                    Text(saved.goal).lineLimit(1).truncationMode(.tail)
                    Text("  ·  step \(saved.index + 1) of \(saved.steps.count)  ·  \(SessionStore.age(of: saved))")
                        .lineLimit(1)
                        .fixedSize()
                }
                .font(Theme.ui(11))
                .foregroundStyle(Theme.slate)
            }
            .allowsHitTesting(false)
            Spacer(minLength: 8)
            Button("Start fresh") { session.discardSaved() }
                .buttonStyle(.plain)
                .font(Theme.ui(11, .medium))
                .foregroundStyle(Theme.slate)
                .help("Forget the unfinished session")
            Button { session.resume() } label: {
                HStack(spacing: 5) {
                    Text("Resume")
                    if session.trimmedGoal.isEmpty { Text("↵").font(Theme.mono(11, .semibold)) }
                }
                .font(Theme.ui(12, .semibold))
                .foregroundStyle(Theme.ink)
                .padding(.vertical, 4)
                .padding(.horizontal, 10)
                .background(Theme.glow, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(Theme.ink3.opacity(0.7), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
    }
}
