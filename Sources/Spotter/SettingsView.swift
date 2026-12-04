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

    var body: some View {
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
        }
        .padding(.top, 4)
        .onChange(of: ai.seesScreen) { _, on in
            // Ask macOS for permission the moment the learner opts in.
            if on && !ScreenCapture.hasPermission { ScreenCapture.requestPermission() }
            allowed = ScreenCapture.hasPermission
        }
        .onReceive(refresh) { _ in allowed = ScreenCapture.hasPermission }
    }

    private var note: String {
        if !ai.seesScreen {
            return "When on, Spotter takes a screenshot at each step and sends it to \(ai.provider.company) so it can draw an arrow at what to click or where to type. Off: nothing on your screen is ever captured."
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
