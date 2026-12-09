import SwiftUI

/// The Settings window: pick the overlay style.
struct SettingsView: View {
    @EnvironmentObject var session: Session
    var updater: Updater?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Style")
                    .font(Theme.ui(20, .semibold))
                    .foregroundStyle(Theme.paper)
                Text("How Spotter looks when it's on. Changes apply right away.")
                    .font(Theme.ui(13))
                    .foregroundStyle(Theme.slate)
            }

            HStack(alignment: .top, spacing: 16) {
                ForEach(Direction.allCases) { direction in
                    StyleCard(direction: direction, selected: session.direction == direction) {
                        session.direction = direction
                    }
                }
            }

            HStack(spacing: 6) {
                Keycap("⌃")
                Keycap("⌥")
                Keycap("S")
                Text("shows or hides Spotter")
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.slate2)
                    .padding(.leading, 4)
            }

            Rectangle().fill(Theme.line).frame(height: 1)

            AISection()

            Rectangle().fill(Theme.line).frame(height: 1)

            MascotSection()

            Rectangle().fill(Theme.line).frame(height: 1)

            VideoSection()

            Rectangle().fill(Theme.line).frame(height: 1)

            if let updater {
                UpdatesRow(updater: updater)
            } else {
                Text("Version \(Updater.version) · updates are off in this development build")
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.slate2)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 28)
        .frame(width: 660)
        .background(Theme.ink)
    }
}

private struct StyleCard: View {
    let direction: Direction
    let selected: Bool
    let pick: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        Button(action: pick) {
            VStack(alignment: .leading, spacing: 14) {
                StylePreview(direction: direction)

                HStack(alignment: .top, spacing: 10) {
                    ZStack {
                        Circle().strokeBorder(selected ? Theme.mint : Theme.slate2, lineWidth: 1.5)
                        if selected { Circle().fill(Theme.mint).frame(width: 8, height: 8) }
                    }
                    .frame(width: 16, height: 16)
                    .padding(.top, 2)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(direction.title)
                            .font(Theme.ui(15, .semibold))
                            .foregroundStyle(Theme.paper)
                        Text(direction.blurb)
                            .font(Theme.ui(12))
                            .foregroundStyle(Theme.slate)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.ink2, in: shape)
            .overlay {
                if selected {
                    shape.strokeBorder(Theme.glow, lineWidth: 1.5)
                } else {
                    shape.strokeBorder(Theme.line, lineWidth: 1)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(direction.title) style")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A miniature screen showing the edge and bar of one style.
private struct StylePreview: View {
    let direction: Direction

    var body: some View {
        let signal = direction == .signal
        let screen = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let bar = RoundedRectangle(cornerRadius: signal ? 9 : 7, style: .continuous)

        ZStack(alignment: .top) {
            Color(hex: 0x12161C)

            if signal {
                screen.stroke(Theme.mint.opacity(0.30), lineWidth: 14).blur(radius: 8)
            }
            screen.strokeBorder(
                LinearGradient(
                    colors: [Theme.mint.opacity(signal ? 1 : 0.6), Theme.cyan.opacity(signal ? 1 : 0.6)],
                    startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: signal ? 2 : 1
            )

            HStack(spacing: signal ? 8 : 7) {
                if signal {
                    SpotMark().scaleEffect(0.66).frame(width: 12, height: 12)
                } else {
                    Circle().fill(Theme.glow).frame(width: 5, height: 5)
                }
                Capsule().fill(Theme.slate2).frame(width: signal ? 96 : 80, height: 4)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, signal ? 9 : 8)
            .frame(width: signal ? 190 : 158, height: signal ? 28 : 23)
            .background(signal ? Theme.signalSurface : Theme.ink2, in: bar)
            .overlay {
                if signal {
                    bar.strokeBorder(Theme.glow, lineWidth: 1)
                } else {
                    bar.strokeBorder(Theme.line2, lineWidth: 1)
                }
            }
            .shadow(color: signal ? Theme.mint.opacity(0.25) : .black.opacity(0.4), radius: 8, y: signal ? 0 : 4)
            .padding(.top, 18)
        }
        .frame(height: 120)
        .clipShape(screen)
    }
}

private struct UpdatesRow: View {
    @ObservedObject var updater: Updater

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Updates")
                    .font(Theme.ui(15, .semibold))
                    .foregroundStyle(Theme.paper)
                Text("Version \(Updater.version)")
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.slate)
            }
            Spacer()
            Toggle("Check automatically", isOn: $updater.automatic)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.mint)
                .font(Theme.ui(12))
                .foregroundStyle(Theme.slate)
            Button("Check Now") { updater.checkForUpdates() }
                .buttonStyle(.plain)
                .font(Theme.ui(13, .medium))
                .foregroundStyle(Theme.paper)
                .padding(.vertical, 7)
                .padding(.horizontal, 14)
                .background(Theme.ink3, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line2, lineWidth: 1))
                .opacity(updater.canCheck ? 1 : 0.4)
                .disabled(!updater.canCheck)
        }
    }
}

// MARK: - AI coach

/// Pick Claude or ChatGPT, choose a model, and store your own API key.
private struct AISection: View {
    @EnvironmentObject var ai: AISettings
    @State private var draft = ""
    @State private var status: Status?
    @State private var testing = false
    @State private var testTask: Task<Void, Never>?

    private enum Status: Equatable {
        case good(String)
        case bad(String)
    }

    var body: some View {
        let provider = ai.provider
        let saved = ai.hasKey[provider] == true

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("AI coach")
                    .font(Theme.ui(20, .semibold))
                    .foregroundStyle(Theme.paper)
                Text("Spotter plans your steps with your own API key. Without one it shows sample steps.")
                    .font(Theme.ui(13))
                    .foregroundStyle(Theme.slate)
            }

            HStack(spacing: 12) {
                HStack(spacing: 0) {
                    ForEach(AIProvider.allCases) { option in
                        Button { ai.provider = option } label: {
                            Text(option.title)
                                .font(Theme.ui(13, option == provider ? .semibold : .medium))
                                .foregroundStyle(option == provider ? Theme.ink : Theme.slate)
                                .padding(.vertical, 6)
                                .padding(.horizontal, 16)
                                .background {
                                    if option == provider { RoundedRectangle(cornerRadius: 7).fill(Theme.glow) }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(option == provider ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(Theme.ink3, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line2, lineWidth: 1))

                Picker("Model", selection: Binding(
                    get: { ai.model(for: provider) },
                    set: { ai.setModel($0, for: provider) }
                )) {
                    ForEach(provider.models) { model in
                        Text(model.label).tag(model.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()

                Spacer()
            }

            HStack(spacing: 8) {
                SecureField(
                    "",
                    text: $draft,
                    prompt: Text(saved ? "Key saved. Paste a new one to replace it." : "Paste your \(provider.company) API key (\(provider.keyPlaceholder))")
                        .foregroundStyle(Theme.slate2)
                )
                .textFieldStyle(.plain)
                .font(Theme.mono(12))
                .foregroundStyle(Theme.paper)
                .tint(Theme.mint)
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
                .background(Theme.ink2, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line2, lineWidth: 1))
                .onSubmit(save)

                SettingsButton("Save", enabled: !draft.trimmingCharacters(in: .whitespaces).isEmpty, action: save)
                SettingsButton(testing ? "Testing…" : "Test", enabled: saved && !testing, action: test)
                SettingsButton("Remove", enabled: saved) {
                    stopTest()
                    ai.removeKey(for: provider)
                    status = .good("Key removed from your Keychain.")
                }
            }

            HStack(spacing: 6) {
                switch status {
                case .good(let text):
                    Circle().fill(Theme.mint).frame(width: 6, height: 6)
                    Text(text).foregroundStyle(Theme.slate)
                case .bad(let text):
                    Circle().fill(Theme.rose).frame(width: 6, height: 6)
                    Text(text).foregroundStyle(Theme.rose)
                case nil:
                    Text(saved
                        ? "Your key is stored in the macOS Keychain. Your goal text is sent to \(provider.company) when you start a session."
                        : "The key is stored only in the macOS Keychain on this Mac.")
                        .foregroundStyle(Theme.slate2)
                    if !saved {
                        Link("Get a key", destination: provider.keysPage)
                            .foregroundStyle(Theme.cyan)
                    }
                }
            }
            .font(Theme.ui(12))
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)

            EditorRow()
            ScreenRow()
            CheckRow()
            UsageRow()
            PracticeRow()
        }
        .onChange(of: ai.provider) {
            stopTest()
            draft = ""
            status = nil
        }
    }

    private func save() {
        let provider = ai.provider
        guard !draft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        stopTest()
        if ai.saveKey(draft, for: provider) {
            draft = ""
            status = .good("Key saved to your Keychain. Use Test to check it.")
        } else {
            status = .bad("Couldn’t save the key to your Keychain.")
        }
    }

    /// A running test is about the old key, so its verdict must not land after a save, remove or switch.
    private func stopTest() {
        testTask?.cancel()
        testTask = nil
        testing = false
    }

    private func test() {
        let provider = ai.provider
        stopTest()
        testing = true
        status = nil
        testTask = Task {
            let result: Status
            switch await ai.loadKey(for: provider) {
            case .value(let key):
                do {
                    try await Planner.verify(provider: provider, key: key)
                    result = .good("\(provider.title) accepted the key.")
                } catch {
                    result = .bad(Planner.describe(error))
                }
            case .notFound:
                result = .bad("That key is no longer in your Keychain. Paste it again and save.")
            case .denied:
                result = .bad("macOS didn’t let Spotter read the key. Allow access when asked, or save the key again.")
            }
            guard !Task.isCancelled else { return }
            status = result
            testing = false
        }
    }
}

private struct SettingsButton: View {
    let title: String
    let enabled: Bool
    let action: () -> Void

    init(_ title: String, enabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.enabled = enabled
        self.action = action
    }

    var body: some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(Theme.ui(13, .medium))
            .foregroundStyle(Theme.paper)
            .padding(.vertical, 7)
            .padding(.horizontal, 12)
            .background(Theme.ink3, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line2, lineWidth: 1))
            .opacity(enabled ? 1 : 0.4)
            .disabled(!enabled)
    }
}

/// Which editor you code in: picked from the list, or left for Spotter to notice on its own.
private struct EditorRow: View {
    @EnvironmentObject var editors: EditorSettings
    @EnvironmentObject var extras: ExtrasSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            picker
            Toggle("Show the glow and highlights only over Spotter and my editor", isOn: $extras.glowOnlyOverEditor)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.mint)
                .font(Theme.ui(13, .medium))
                .foregroundStyle(Theme.paper)
            Text(extras.glowOnlyOverEditor && editors.currentID == nil
                ? "Spotter doesn’t know your editor yet, so they stay on over every app. Open your editor or pick it above to hide them elsewhere."
                : extras.glowOnlyOverEditor
                ? "They fade out while you are in a browser or another app, and come back when you return to your editor, a terminal or Spotter. The bar stays where it is."
                : "They stay on screen over every app while Spotter is showing.")
                .font(Theme.ui(12))
                .foregroundStyle(Theme.slate2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var picker: some View {
        HStack(spacing: 12) {
            Text("Editor")
                .font(Theme.ui(13, .medium))
                .foregroundStyle(Theme.paper)

            Picker("Editor", selection: $editors.choice) {
                Text("Detect automatically").tag(EditorSettings.automatic)
                Divider()
                ForEach(Editor.all) { editor in
                    Text(editor.name).tag(editor.id)
                }
                Divider()
                Text("Other (don’t tell the AI)").tag(EditorSettings.none)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()

            Text(note)
                .font(Theme.ui(12))
                .foregroundStyle(Theme.slate2)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    private var note: String {
        // Better Comments installed: practice files get comments in its coloured tags.
        let tags = editors.commentTags.isEmpty ? "" : " Practice files use your Better Comments tags."
        if editors.isAutomatic {
            return editors.detectedAppName.map { "Spotter noticed \($0). The AI is told which editor you use." + tags }
                ?? "No editor seen yet. Open yours and Spotter will pick it up."
        }
        if editors.choice == EditorSettings.none { return "The AI isn’t told which editor you use." }
        return "The AI is told which editor you use." + tags
    }
}

/// Lets Spotter look at the screen so it can point at things. Off until the learner switches it on.
private struct ScreenRow: View {
    @EnvironmentObject var ai: AISettings
    @EnvironmentObject var extras: ExtrasSettings
    @State private var allowed = ScreenCapture.hasPermission
    private let refresh = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Toggle("Point at things on my screen", isOn: $ai.seesScreen)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(Theme.mint)
                    .font(Theme.ui(13, .medium))
                    .foregroundStyle(Theme.paper)
                Spacer(minLength: 0)
                if ai.seesScreen && !allowed {
                    SettingsButton("Open System Settings") { ScreenCapture.openSystemSettings() }
                }
            }
            Text(note)
                .font(Theme.ui(12))
                .foregroundStyle(ai.seesScreen && !allowed ? Theme.amber : Theme.slate2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if ai.seesScreen { markRow }
            if ai.seesScreen, ai.model(for: ai.provider) != Planner.pointingModel(provider: ai.provider, chosen: "", lighter: true) { lighterRow }
        }
        .padding(.top, 4)
        .onChange(of: ai.seesScreen) { _, on in
            // Ask macOS for permission the moment the learner opts in.
            if on && !ScreenCapture.hasPermission { ScreenCapture.requestPermission() }
            allowed = ScreenCapture.hasPermission
        }
        .onReceive(refresh) { _ in allowed = ScreenCapture.hasPermission }
    }

    /// How the place is marked: a box or a box with an arrow, and the box's colour.
    private var markRow: some View {
        HStack(spacing: 10) {
            Text("Mark the spot with")
                .font(Theme.ui(13, .medium))
                .foregroundStyle(Theme.paper)
            Picker("Mark the spot with", selection: $extras.pointerStyle) {
                ForEach(PointerStyle.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            Text("Colour")
                .font(Theme.ui(13, .medium))
                .foregroundStyle(Theme.paper)
            Picker("Highlight colour", selection: $extras.pointerColour) {
                ForEach(PointerColour.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(extras.pointerColour.fixed.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Theme.glowDiagonal), lineWidth: 2)
                .frame(width: 30, height: 16)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }

    /// Pointing with the provider's lightest model: much cheaper, perhaps less exact.
    private var lighterRow: some View {
        let name = ai.provider.models.first { $0.id == Planner.pointingModel(provider: ai.provider, chosen: "", lighter: true) }?.label ?? "a lighter model"
        return VStack(alignment: .leading, spacing: 6) {
            Toggle("Use a lighter model for pointing (\(name))", isOn: $ai.lighterPointing)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.mint)
                .font(Theme.ui(13, .medium))
                .foregroundStyle(Theme.paper)
            Text("Pointing is one of the largest parts of what a session costs. The lighter model makes it far cheaper, but its boxes may be less exact on small buttons. Your chosen model still plans the steps and checks your work.")
                .font(Theme.ui(12))
                .foregroundStyle(Theme.slate2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
    }

    private var note: String {
        if !ai.seesScreen {
            return "When on, Spotter takes a screenshot at each step and sends it to \(ai.provider.company) so it can highlight what to click or where to type. Off: nothing on your screen is ever captured."
        }
        if !allowed {
            return "macOS hasn’t allowed it yet. Turn on Spotter under Screen & System Audio Recording, then quit and reopen Spotter."
        }
        return "On. A screenshot of your screen (without Spotter’s own windows) is sent to \(ai.provider.company) when a session starts and at each step. Needs an API key."
    }
}

/// Where practice files are kept: one main folder, with a subfolder per practice item.
private struct PracticeRow: View {
    @EnvironmentObject var practice: PracticeSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Practice folder")
                .font(Theme.ui(13, .medium))
                .foregroundStyle(Theme.paper)
            PracticeFolderField()
            Text(practice.folder != nil
                ? "Each practice item Spotter creates becomes a subfolder of \(practice.displayPath). Paste a new path to change it."
                : (practice.path.isEmpty ? PracticeSettings.instructions : "Spotter can no longer use \(practice.displayPath). " + PracticeSettings.instructions))
                .font(Theme.ui(12))
                .foregroundStyle(practice.folder == nil && !practice.path.isEmpty ? Theme.amber : Theme.slate2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }
}

/// Whether the AI looks at the learner's work before each step is left.
private struct CheckRow: View {
    @EnvironmentObject var ai: AISettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Check my work before moving on", isOn: $ai.checksWork)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.mint)
                .font(Theme.ui(13, .medium))
                .foregroundStyle(Theme.paper)
            Text(ai.checksWork
                ? "When you press Next, \(ai.provider.company) reads your practice file (and your screen, if pointing is on) and says whether the step is done. Press Next again to move on regardless."
                : "Off: Next moves straight to the following step.")
                .font(Theme.ui(12))
                .foregroundStyle(Theme.slate2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }
}

/// How many tokens the AI calls have really used since Spotter was opened.
private struct UsageRow: View {
    @ObservedObject private var usage = UsageLog.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text("Tokens used since Spotter opened")
                    .font(Theme.ui(13, .medium))
                    .foregroundStyle(Theme.paper)
                Spacer(minLength: 0)
                if let url = usage.logURL, FileManager.default.fileExists(atPath: url.path) {
                    SettingsButton("Show the log") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            }
            Text(summary)
                .font(Theme.ui(12))
                .foregroundStyle(Theme.slate2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    private var summary: String {
        let all = usage.total
        guard all.calls > 0 else {
            return "Nothing yet. Each AI call is counted here as your provider reports it, and added to a log on this Mac. Only numbers are kept, never your code or screen."
        }
        func count(_ n: Int) -> String { n.formatted(.number) }
        let parts = UsageLog.Kind.allCases.compactMap { kind -> String? in
            guard let use = usage.totals[kind], use.calls > 0 else { return nil }
            return "\(kind.title): \(count(use.input + use.output)) tokens, \(use.calls) call\(use.calls == 1 ? "" : "s")"
        }
        return "\(count(all.input)) in and \(count(all.output)) out, over \(all.calls) call\(all.calls == 1 ? "" : "s"). " + parts.joined(separator: " · ") + "."
    }
}

// MARK: - Mascot

private struct MascotSection: View {
    @EnvironmentObject var extras: ExtrasSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Mascot")
                    .font(Theme.ui(20, .semibold))
                    .foregroundStyle(Theme.paper)
                Text("Terminal Spotter works out while Spotter thinks, celebrates when a step is right, and can read each step to you. Drag it anywhere on screen.")
                    .font(Theme.ui(13))
                    .foregroundStyle(Theme.slate)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 24) {
                Toggle("Show the mascot", isOn: $extras.showsMascot)
                Toggle("Read steps aloud", isOn: $extras.readsAloud)
                    .disabled(!extras.showsMascot)
                Spacer(minLength: 0)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.mint)
            .font(Theme.ui(13, .medium))
            .foregroundStyle(Theme.paper)

            HStack(spacing: 10) {
                Text("Size")
                    .font(Theme.ui(13, .medium))
                    .foregroundStyle(Theme.paper)
                Slider(value: $extras.mascotSize, in: ExtrasSettings.mascotSizes)
                    .controlSize(.small)
                    .tint(Theme.mint)
                    .frame(width: 220)
                    .disabled(!extras.showsMascot)
                Spacer(minLength: 0)
            }
            if !MascotAssets.shared.isAvailable {
                Text("The mascot’s artwork is missing from this build.")
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.amber)
            } else if extras.readsAloud && extras.showsMascot {
                VoiceRows()
            }
        }
    }
}

// MARK: - Videos

/// "Show me a video": turned on here, along with the free helper it needs and where videos open.
private struct VideoSection: View {
    @EnvironmentObject var extras: ExtrasSettings
    @State private var helper = VideoHelper.locate()
    @State private var version: String?
    @State private var progress: Double?
    @State private var problem: String?
    @State private var braveInstalled = ExtrasSettings.braveURL != nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Videos")
                    .font(Theme.ui(20, .semibold))
                    .foregroundStyle(Theme.paper)
                Text("Adds “Show me a video” under each step. Spotter searches YouTube, and the AI picks a video and the moment in it that explains the step.")
                    .font(Theme.ui(13))
                    .foregroundStyle(Theme.slate)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Toggle("Offer videos for steps", isOn: $extras.findsVideos)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.mint)
                .font(Theme.ui(13, .medium))
                .foregroundStyle(Theme.paper)

            if extras.findsVideos {
                helperRow
                destinationRow
                Text("Spotter reads YouTube’s search results and captions the way a browser does, not through an official YouTube service, so this can stop working when YouTube changes things. It never signs in and never downloads videos.")
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.slate2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: helper) {
            version = nil
            if let helper { version = await VideoHelper.version(of: helper) }
        }
    }

    @ViewBuilder
    private var helperRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Circle().fill(helper == nil ? Theme.amber : Theme.mint).frame(width: 6, height: 6)
                Text(helper == nil
                    ? "Needs a free helper, yt-dlp, to search YouTube."
                    : "Helper ready: yt-dlp\(version.map { " " + $0 } ?? "").")
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.slate)
                Spacer(minLength: 8)
                if let progress {
                    ProgressView(value: progress).frame(width: 120).controlSize(.small).tint(Theme.mint)
                } else {
                    SettingsButton(helper == nil ? "Download helper" : "Update helper", action: download)
                }
            }
            if helper == nil, progress == nil {
                Text("Downloads yt-dlp (about 35 MB), free open-source software, from its official GitHub page, checks it against the published checksum, and keeps it in Spotter’s own folder. Or install it yourself with Homebrew: brew install yt-dlp.")
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.slate2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem {
                Text(problem)
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.rose)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var destinationRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text("Open videos in")
                    .font(Theme.ui(13, .medium))
                    .foregroundStyle(Theme.paper)
                Picker("Open videos in", selection: $extras.videoDestination) {
                    Text(VideoDestination.spotter.title).tag(VideoDestination.spotter)
                    Text(braveInstalled ? "Brave" : "Brave (not installed)").tag(VideoDestination.brave)
                    Text(VideoDestination.browser.title).tag(VideoDestination.browser)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                Spacer(minLength: 0)
            }
            Group {
                switch extras.videoDestination {
                case .spotter:
                    Text("A small window that stays on top of your code. Move and resize it freely; its title bar has a button to open the same moment in \(braveInstalled ? "Brave" : "your browser").")
                case .brave where !braveInstalled:
                    HStack(spacing: 6) {
                        Text("Brave is a free browser that blocks most ads and trackers, including on YouTube. Until it’s installed, videos open in your default browser.")
                        Link("Get Brave", destination: ExtrasSettings.braveDownloadPage).foregroundStyle(Theme.cyan)
                    }
                case .brave:
                    Text("Videos open in Brave at the right moment. For a floating picture, use Brave’s own picture-in-picture button on the video; another app can’t switch that on for you.")
                case .browser:
                    Text("Videos open in your default browser at the right moment.")
                }
            }
            .font(Theme.ui(12))
            .foregroundStyle(Theme.slate2)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { braveInstalled = ExtrasSettings.braveURL != nil }
    }

    private func download() {
        problem = nil
        progress = 0
        Task {
            do {
                let installed = try await VideoHelper.install { value in
                    Task { @MainActor in progress = value }
                }
                helper = installed
                version = await VideoHelper.version(of: installed)
            } catch {
                problem = (error as? VideoError)?.message ?? error.localizedDescription
            }
            progress = nil
        }
    }
}

/// Which voice reads aloud: the Mac's own, or the natural voice that is downloaded once.
private struct VoiceRows: View {
    @EnvironmentObject var extras: ExtrasSettings
    @EnvironmentObject var narrator: Narrator

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("Voice")
                    .font(Theme.ui(13, .medium))
                    .foregroundStyle(Theme.paper)
                Picker("Voice", selection: $extras.voiceKind) {
                    Text("My Mac’s voice").tag("system")
                    Text(narrator.natural == .ready ? "Natural voice" : "Natural voice (not ready)").tag("natural")
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                if extras.voiceKind == "natural", narrator.natural == .ready, narrator.naturalVoices.count > 1 {
                    Picker("Natural voice", selection: $extras.naturalVoice) {
                        Text(Self.pretty(Narrator.defaultNaturalVoice)).tag("")
                        ForEach(narrator.naturalVoices.filter { $0 != Narrator.defaultNaturalVoice }, id: \.self) { name in
                            Text(Self.pretty(name)).tag(name)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                Spacer(minLength: 0)
                SettingsButton("Hear it") {
                    narrator.speak("This is how I sound. A Set keeps each value only once, so adding the same thing twice changes nothing.")
                }
            }

            HStack(spacing: 10) {
                Text("Speed")
                    .font(Theme.ui(13, .medium))
                    .foregroundStyle(Theme.paper)
                Slider(value: $extras.speechSpeed, in: ExtrasSettings.speechSpeeds)
                    .controlSize(.small)
                    .tint(Theme.mint)
                    .frame(width: 220)
                Spacer(minLength: 0)
            }

            naturalRow

            Text(extras.voiceKind == "natural" && narrator.natural == .ready
                ? "The natural voice is computer-generated and runs entirely on your Mac; nothing you hear is sent anywhere. Click the mascot to stop it, or to hear the step again."
                : "Using \(narrator.systemVoiceName)."
                    + (narrator.systemVoiceIsBasic ? " This is your Mac’s basic voice. The natural voice below sounds far smoother; or add a Premium voice in System Settings › Accessibility › Spoken Content › System Voice › Manage Voices." : "")
                    + " Click the mascot to stop it, or to hear the step again.")
                .font(Theme.ui(12))
                .foregroundStyle(Theme.slate2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "en_us_Zoey" reads better as "Zoey (US)".
    static func pretty(_ name: String) -> String {
        let parts = name.split(separator: "_").map(String.init)
        guard parts.count >= 3, parts[0].count == 2, parts[1].count == 2 else { return name.capitalized }
        return "\(parts[2...].joined(separator: " ").capitalized) (\(parts[1].uppercased()))"
    }

    @ViewBuilder
    private var naturalRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            switch narrator.natural {
            case .unavailable(let reason):
                dot(Theme.slate2)
                Text(reason).foregroundStyle(Theme.slate2)
            case .notDownloaded:
                dot(Theme.amber)
                Text("Natural voice: a smooth, human-sounding voice that runs on your Mac. One download, \(Narrator.naturalVoiceSize), free.")
                    .foregroundStyle(Theme.slate)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                SettingsButton("Download natural voice") { narrator.downloadNaturalVoice() }
            case .downloading(let fraction):
                dot(Theme.cyan)
                Text("Downloading the natural voice…").foregroundStyle(Theme.slate)
                ProgressView(value: fraction).frame(width: 140).controlSize(.small).tint(Theme.mint)
            case .preparing:
                dot(Theme.cyan)
                Text("Getting the natural voice ready. The first time can take a minute or two; your Mac’s voice is used meanwhile.")
                    .foregroundStyle(Theme.slate)
                    .fixedSize(horizontal: false, vertical: true)
            case .ready:
                dot(Theme.mint)
                Text("Natural voice ready.").foregroundStyle(Theme.slate)
                Spacer(minLength: 8)
                SettingsButton("Delete") { narrator.deleteNaturalVoice() }
            case .failed(let message):
                dot(Theme.rose)
                Text(message).foregroundStyle(Theme.rose).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                SettingsButton("Try again") { narrator.downloadNaturalVoice() }
                SettingsButton("Delete") { narrator.deleteNaturalVoice() }
            }
        }
        .font(Theme.ui(12))
    }

    private func dot(_ colour: Color) -> some View {
        Circle().fill(colour).frame(width: 6, height: 6)
    }
}
