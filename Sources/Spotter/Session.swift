import AppKit
import Foundation
import SwiftUI

/// The visual styles from the design file. Chosen in Settings.
enum Direction: String, CaseIterable, Identifiable {
    case signal  // bold edge, wide bar with gradient stroke
    case quiet   // thin edge, compact glass bar

    var id: String { rawValue }
    var title: String { self == .signal ? "Signal" : "Quiet" }
    var blurb: String {
        self == .signal
            ? "Unmistakably on. Bold edge, wide bar, glowing Next."
            : "The coach in the corner of your eye. Thin edge, compact glass bar."
    }
}

enum Phase: Equatable {
    case idle
    case thinking
    /// The AI wrote a practice file; waiting for the learner to create it or skip.
    case starter
    case step(Int)
    /// Planning failed; the message says why in plain words.
    case failed(String)
}

/// What the on-screen pointer is doing for the current step.
enum Pointing: Equatable {
    /// Not in use: no key, screen access off, or sample steps.
    case off
    case looking
    case found(String)
    case nothing
    case failed(String)
}

@MainActor
final class Session: ObservableObject {
    @Published var direction: Direction {
        didSet { UserDefaults.standard.set(direction.rawValue, forKey: "direction") }
    }
    @Published var goal = ""
    @Published var phase: Phase = .idle
    @Published var steps: [Planner.Step] = []
    @Published private(set) var summary = ""
    @Published private(set) var starter: Planner.Starter?
    /// Where the practice file was saved, once created.
    @Published private(set) var starterFile: URL?
    /// Where to draw the arrow, in 0...1 of the screen (origin top-left), when something was found.
    @Published private(set) var pointer: Planner.Target?
    @Published private(set) var pointing: Pointing = .off
    /// Bumped whenever the text field should take focus again.
    @Published var focusTick = 0

    var onDismiss: () -> Void = {}
    private var planning: Task<Void, Never>?
    private var looking: Task<Void, Never>?

    /// Provider, model and API key. When nil or no key is saved, sample steps are used.
    var ai: AISettings?
    /// Which editor the learner uses, passed to the AI so steps can fit it.
    var editors: EditorSettings?
    /// Where practice files are saved.
    var practice: PracticeSettings?
    /// Takes a screenshot sized for the given model limits. Set by the window controller.
    var capture: (((edge: Int, tokens: Int)) async throws -> Planner.Image)?
    /// Who is planning the current session: a provider name, or nil for sample steps.
    @Published private(set) var planner: String?
    /// The provider, model and key in use for this session's follow-up requests.
    private var active: (provider: AIProvider, model: String, key: String)?

    init(direction: Direction? = nil, goal: String = "", phase: Phase = .idle, pointer: Planner.Target? = nil) {
        let saved = UserDefaults.standard.string(forKey: "direction").flatMap(Direction.init(rawValue:))
        self.direction = direction ?? saved ?? .signal
        self.goal = goal
        self.phase = phase
        // Only still renders pass a pointer in, to show what the arrow looks like.
        self.pointer = pointer
        if let pointer { pointing = .found(pointer.label) }
        switch phase {
        case .step: steps = Session.placeholderSteps
        case .starter:
            steps = Session.placeholderSteps
            starter = Planner.Starter(filename: "loops.py", content: "# practice\n")
        default: break
        }
    }

    var trimmedGoal: String { goal.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Whether the learner let Spotter look at the screen and a real AI is in use.
    private var canSee: Bool { ai?.seesScreen == true && capture != nil }

    func start() {
        guard !trimmedGoal.isEmpty else { return }
        switch phase {
        case .idle, .failed: break
        default: return
        }
        let goal = trimmedGoal
        let editor = editors?.currentName
        let commentTags = CommentStyle.promptLine(editors?.commentTags ?? [])
        let settings = ai
        let provider = settings?.provider
        // Decided from the saved-key flag alone, so starting never waits on the Keychain.
        let usesAI = provider.map { settings?.hasKey[$0] == true } ?? false
        let model = provider.map { settings?.model(for: $0) ?? $0.defaultModel }
        let sees = usesAI && canSee
        planner = usesAI ? provider?.title : nil
        clearPointer()
        active = nil
        starter = nil
        starterFile = nil
        summary = ""
        phase = .thinking

        planning?.cancel()
        planning = Task { [weak self] in
            let result: Result<Planner.Plan, Error>
            var credentials: (AIProvider, String, String)?
            if usesAI, let settings, let provider, let model {
                switch await settings.loadKey(for: provider) {
                case .value(let key):
                    credentials = (provider, model, key)
                    // A look at the screen helps the AI tell whether there is code to work with. Optional.
                    var image: Planner.Image?
                    if sees, self?.canSee == true, let capture = self?.capture {
                        image = try? await capture(Planner.imageLimits(provider: provider, model: model))
                    }
                    do {
                        result = .success(try await Planner.plan(
                            provider: provider, model: model, key: key, goal: goal, editor: editor,
                            commentTags: commentTags, image: image))
                    } catch {
                        result = .failure(error)
                    }
                case .notFound:
                    result = .failure(Planner.Failure(
                        message: "Your \(provider.company) API key is no longer in the Keychain. Save it again in Settings."))
                case .denied:
                    // A saved key we can't read must never quietly turn into sample steps.
                    result = .failure(Planner.Failure(
                        message: "Spotter couldn’t read your \(provider.company) API key from the Keychain. Allow access when macOS asks, or save the key again in Settings."))
                }
            } else {
                // No API key saved: show the sample session from the design file.
                try? await Task.sleep(for: .seconds(1.6))
                result = .success(Planner.Plan(steps: Session.placeholderSteps))
            }
            guard let self, !Task.isCancelled, self.phase == .thinking else { return }
            switch result {
            case .success(let plan):
                if let credentials { self.active = (credentials.0, credentials.1, credentials.2) }
                self.steps = plan.steps
                self.summary = plan.summary
                self.starter = plan.starter
                if plan.starter != nil {
                    self.phase = .starter
                } else {
                    self.show(step: 0)
                }
            case .failure(let error):
                self.phase = .failed(Planner.describe(error))
            }
        }
    }

    var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    // MARK: Starter file

    /// Saves the practice file, opens it in the editor, and moves on to the first step.
    func createStarter() {
        guard phase == .starter, let starter else { return }
        // No practice folder yet: take whatever has been pasted, or stay here until one is given.
        if practice?.folder == nil, practice?.saveDraft() != true { return }
        guard let root = practice?.folder else { return }
        do {
            let saved = try PracticeFiles.write(starter, goal: trimmedGoal, in: root)
            starterFile = saved.file
            PracticeFiles.open(folder: saved.folder, file: saved.file, editorApp: editors?.appURL)
            // Give the editor a moment to open the file before looking at the screen.
            show(step: 0, pointAfter: 3.5)
        } catch {
            phase = .failed(Planner.describe(error))
        }
    }

    func skipStarter() {
        guard phase == .starter else { return }
        practice?.reset()
        show(step: 0)
    }

    // MARK: Steps

    private func show(step index: Int, pointAfter delay: Double = 0) {
        phase = .step(index)
        point(after: delay)
    }

    func next() {
        guard case .step(let i) = phase else { return }
        if i + 1 < steps.count { show(step: i + 1) } else { finish() }
    }

    func back() {
        guard case .step(let i) = phase, i > 0 else { return }
        show(step: i - 1)
    }

    // MARK: Pointing

    /// Looks at the screen and points at what the current step is about. Safe to call again at any time.
    func point(after delay: Double = 0) {
        looking?.cancel()
        pointer = nil
        guard case .step(let index) = phase, steps.indices.contains(index),
              let active, canSee, let capture
        else {
            pointing = .off
            return
        }
        let step = steps[index].text, goal = trimmedGoal, editor = editors?.currentName
        pointing = .looking
        looking = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            let outcome: Pointing
            var target: Planner.Target?
            do {
                guard !Task.isCancelled else { return }
                // The learner may have switched screen access off while this was waiting.
                guard self?.canSee == true else {
                    if self?.phase == .step(index) { self?.pointing = .off }
                    return
                }
                let image = try await capture(Planner.imageLimits(provider: active.provider, model: active.model))
                target = try await Planner.locate(
                    provider: active.provider, model: active.model, key: active.key,
                    goal: goal, step: step, editor: editor, image: image)
                outcome = target.map { .found($0.label) } ?? .nothing
            } catch {
                outcome = .failed(Planner.describe(error))
            }
            // Only apply the answer if the learner is still on the step it was for.
            guard let self, !Task.isCancelled, self.phase == .step(index) else { return }
            self.pointer = target
            self.pointing = outcome
        }
    }

    /// Takes the arrow down and drops any look in progress (overlay hidden, or screen access switched off).
    func stopPointing() { clearPointer() }

    private func clearPointer() {
        looking?.cancel()
        looking = nil
        pointer = nil
        pointing = .off
    }

    // MARK: Leaving

    /// Esc: stop thinking, or close the overlay.
    func escape() {
        if phase == .thinking || isFailed {
            planning?.cancel()
            phase = .idle
            focusTick += 1
        } else {
            finish()
        }
    }

    func finish() {
        planning?.cancel()
        clearPointer()
        practice?.reset()
        active = nil
        phase = .idle
        goal = ""
        steps = []
        starter = nil
        starterFile = nil
        summary = ""
        onDismiss()
    }

    /// Sample session from the design file. Backticks mark inline code.
    static let placeholderSteps: [Planner.Step] = [
        "Open patients.py and read `has_allergy` from top to bottom. Say out loud what it returns for one patient.",
        "Find `has_allergy` in patients.py. It compares the drug name exactly, so “Penicillin” won’t match “penicillin”.",
        "Pick one form to compare in. Lowercase is the usual choice: `drug.lower()`.",
        "The list needs the same treatment. Lowercase each entry in `patient.allergies` before you compare.",
        "Run it with `has_allergy(patients[0], \"Penicillin\")`. It should now return `True`.",
        "Add a test in test_patients.py for mixed capitals, then delete the `TODO` comment.",
    ].map { Planner.Step(text: $0) }
}
