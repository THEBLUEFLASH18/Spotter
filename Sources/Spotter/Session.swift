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

/// Where the check of the learner's work on the current step stands.
enum Review: Equatable {
    case none
    case checking
    /// The AI thinks the step isn't done yet; the message says what to look at.
    case needsWork(String)
    /// The last step passed; shown before the session ends.
    case passed(String)
    /// The check couldn't be made on the last step (no credit, offline…); the message says why.
    case unchecked(String)
}

/// Where the search for a video about the current step stands.
enum VideoState: Equatable {
    case idle
    case searching
    case failed(String)
    /// A video was opened; the message says what the learner will see.
    case playing(String)
}

/// What the on-screen pointer is doing for the current step.
enum Pointing: Equatable {
    /// Not in use: no key, screen access off, or sample steps.
    case off
    case looking
    case found(String)
    case nothing
    /// The plan said this step has nothing on screen, so no screenshot was taken. "Look anyway" overrides.
    case skipped
    case failed(String)
}

@MainActor
final class Session: ObservableObject {
    @Published var direction: Direction {
        didSet { UserDefaults.standard.set(direction.rawValue, forKey: "direction") }
    }
    /// How much to teach: chosen in the bar before starting, and it sets the glow colour.
    @Published var mode: Mode {
        didSet {
            Theme.accent = celebrating ? .correct : mode.accent
            UserDefaults.standard.set(mode.rawValue, forKey: "mode")
        }
    }
    @Published var goal = ""
    @Published var phase: Phase = .idle
    /// The check of the learner's work on the step that is showing.
    @Published private(set) var review: Review = .none
    /// What the AI said about the step just passed, shown on the next one.
    @Published private(set) var praise: String?
    /// True for a moment after a step is checked and found right: everything glows green.
    @Published private(set) var celebrating = false {
        didSet { Theme.accent = celebrating ? .correct : mode.accent }
    }
    private var celebration: Task<Void, Never>?
    /// Changes whenever the glow colour does, so views that draw in it can be rebuilt.
    var accentKey: String { celebrating ? "correct" : mode.rawValue }
    /// The subfolder name the AI was told its practice file would be saved in, if it was told one.
    private var plannedSubfolder: String?
    /// An unfinished session from earlier that the learner can pick up again. Shown at the prompt.
    @Published private(set) var resumable: SavedSession?
    /// Where the session is saved; nil for the throwaway sessions used in still renders and tests.
    private let storeURL: URL?
    /// Which AI and model planned the current session, kept so a saved session records them
    /// even before the API key has been read again.
    private var sessionAI: (provider: AIProvider, model: String?)?
    /// After resuming, the API key is being read back from the Keychain (macOS may be asking the learner).
    private var restoringKey = false
    private var keyRestore: Task<Void, Never>?
    /// The step whose check is waiting for that key.
    private var checkAwaitingKey: Int?
    /// Something the learner should know on this step that isn't praise: a check that couldn't run,
    /// or what to do if the editor opened the folder with its extensions switched off.
    @Published private(set) var note: String?
    /// The saved files as they were at the last check, to notice "nothing was saved since".
    private var lastSaved: [String] = []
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

    /// Called when the overlay should close; true when the learner finished the last step.
    var onDismiss: (Bool) -> Void = { _ in }
    private var planning: Task<Void, Never>?
    private var looking: Task<Void, Never>?
    private var checking: Task<Void, Never>?
    private var watching: Task<Void, Never>?
    /// The search for a video about the step that is showing.
    @Published private(set) var video: VideoState = .idle
    /// Mascot, read-aloud and video preferences.
    var extras: ExtrasSettings?
    /// Opens a video at a second: (id, start, title). Set by the window controller.
    var playVideo: ((String, Int, String) -> Void)?
    /// The folder of the practice file created this session, whose files are sent for checking.
    private var sessionFolder: URL?

    /// Provider, model and API key. When nil or no key is saved, sample steps are used.
    var ai: AISettings?
    /// Which editor the learner uses, passed to the AI so steps can fit it.
    var editors: EditorSettings?
    /// Where practice files are saved.
    var practice: PracticeSettings?
    /// Takes a screenshot sized for the given model limits. Set by the window controller.
    var capture: (((edge: Int, tokens: Int)) async throws -> Planner.Image)?
    /// Asked just before a pointing screenshot: false while the highlights are hidden because another app
    /// is in front, so Spotter neither captures that app nor pays for a look nobody would see.
    var mayLook: (() -> Bool)?
    /// A look was skipped because mayLook said no; the overlay looks once the highlights come back.
    private(set) var lookDeferred = false
    /// Who is planning the current session: a provider name, or nil for sample steps.
    @Published private(set) var planner: String?
    /// The provider, model and key in use for this session's follow-up requests.
    private var active: (provider: AIProvider, model: String, key: String)?

    init(direction: Direction? = nil, goal: String = "", phase: Phase = .idle, pointer: Planner.Target? = nil,
         storeURL: URL? = nil) {
        self.storeURL = storeURL
        self.resumable = storeURL.flatMap { SessionStore.load(from: $0) }
        let saved = UserDefaults.standard.string(forKey: "direction").flatMap(Direction.init(rawValue:))
        self.direction = direction ?? saved ?? .signal
        // `--mode learn` on the command line overrides the saved mode (for demos and still renders).
        let arguments = CommandLine.arguments
        let flagged = arguments.firstIndex(of: "--mode").flatMap { $0 + 1 < arguments.count ? Mode(rawValue: arguments[$0 + 1]) : nil }
        let savedMode = flagged ?? UserDefaults.standard.string(forKey: "mode").flatMap(Mode.init(rawValue:))
        self.mode = savedMode ?? .practice
        Theme.accent = (savedMode ?? .practice).accent
        // `--demo-correct` shows the green "that's right" glow without a session (for checking the look).
        if arguments.contains("--demo-correct") {
            celebrating = true
            Theme.accent = .correct
        }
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
        // Return on an empty field picks up the saved session, when there is one.
        if trimmedGoal.isEmpty, phase == .idle, resumable != nil { return resume() }
        guard !trimmedGoal.isEmpty else { return }
        switch phase {
        case .idle, .failed: break
        default: return
        }
        let goal = trimmedGoal
        let editor = editors?.currentName
        let commentTags = CommentStyle.promptLine(editors?.commentTags ?? [])
        let mode = self.mode
        // Where a practice file would land, so the AI can write run commands that work from the terminal,
        // which opens in the main practice folder. Not needed when only the session folder is opened.
        let subfolder: String? = practice?.folder.flatMap { root in
            PracticeFiles.isBroadFolder(root) ? nil : PracticeFiles.nextFolderName(goal: goal, in: root)
        }
        plannedSubfolder = subfolder
        let settings = ai
        let provider = settings?.provider
        // Decided from the saved-key flag alone, so starting never waits on the Keychain.
        let usesAI = provider.map { settings?.hasKey[$0] == true } ?? false
        let model = provider.map { settings?.model(for: $0) ?? $0.defaultModel }
        let sees = usesAI && canSee
        planner = usesAI ? provider?.title : nil
        clearPointer()
        clearReview()
        sessionFolder = nil
        active = nil
        starter = nil
        starterFile = nil
        summary = ""
        phase = .thinking
        keyRestore?.cancel()
        restoringKey = false
        checkAwaitingKey = nil
        // The old session stays on disk until a new plan actually arrives.
        resumable = nil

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
                            commentTags: commentTags, mode: mode, subfolder: subfolder, image: image))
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
                self.sessionAI = credentials.map { ($0.0, $0.1) }
                self.steps = plan.steps
                self.summary = plan.summary
                self.starter = plan.starter
                if plan.starter != nil {
                    self.phase = .starter
                    self.persist()
                } else {
                    self.show(step: 0)
                }
            case .failure(let error):
                self.phase = .failed(Planner.describe(error))
                self.reloadResumable()
            }
        }
    }

    // MARK: Picking up where you left off

    /// Saves the session as it stands. Called after every change that matters.
    private func persist() {
        guard let storeURL, !steps.isEmpty else { return }
        var index = 0
        if case .step(let i) = phase { index = i }
        let saved = SavedSession(
            goal: trimmedGoal, mode: mode.rawValue,
            steps: steps.map { SavedSession.Step(text: $0.text, why: $0.why, check: $0.check, video: $0.video, point: $0.point) },
            index: index, summary: summary,
            starter: phase == .starter ? starter.map { SavedSession.Starter(filename: $0.filename, content: $0.content) } : nil,
            sessionFolder: sessionFolder?.path, starterFile: starterFile?.path, plannedSubfolder: plannedSubfolder,
            provider: sessionAI?.provider.rawValue, model: sessionAI?.model, savedAt: Date())
        SessionStore.save(saved, to: storeURL)
    }

    private func reloadResumable() {
        resumable = storeURL.flatMap { SessionStore.load(from: $0) }
    }

    /// Brings back the saved session at the step it was on.
    func resume() {
        guard phase == .idle, let saved = resumable else { return }
        planning?.cancel()
        clearPointer()
        clearReview()
        resumable = nil
        if let savedMode = Mode(rawValue: saved.mode) { mode = savedMode }
        goal = saved.goal
        steps = saved.steps.map { Planner.Step(text: $0.text, why: $0.why, check: $0.check, video: $0.video, point: $0.point ?? true) }
        summary = saved.summary
        plannedSubfolder = saved.plannedSubfolder
        // The practice file may have been moved or deleted since; only keep what is still there.
        let manager = FileManager.default
        sessionFolder = saved.sessionFolder.flatMap { manager.fileExists(atPath: $0) ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
        starterFile = saved.starterFile.flatMap { manager.fileExists(atPath: $0) ? URL(fileURLWithPath: $0) : nil }
        lastSaved = sessionFolder.map { PracticeFiles.readSession(folder: $0).map(\.content) } ?? []

        let provider = saved.provider.flatMap(AIProvider.init(rawValue:))
        planner = provider?.title
        sessionAI = provider.map { ($0, saved.model) }
        active = nil
        if let pending = saved.starter {
            starter = Planner.Starter(filename: pending.filename, content: pending.content)
            phase = .starter
        } else {
            starter = nil
            show(step: saved.index, note: "Welcome back. You were on this step.")
        }

        // Checking, pointing and videos need the API key again; fetch it without holding the steps up.
        guard let provider, let settings = ai, settings.hasKey[provider] == true else {
            if provider != nil, case .step = phase {
                note = "Welcome back. No API key is saved now, so Spotter can’t check your work or point this session."
            }
            return
        }
        let model = saved.model.flatMap { id in provider.models.contains { $0.id == id } ? id : nil } ?? settings.model(for: provider)
        let resumedSteps = steps
        restoringKey = true
        keyRestore?.cancel()
        keyRestore = Task { [weak self] in
            let result = await settings.loadKey(for: provider)
            // Still the same session? The learner may have finished or started another meanwhile.
            guard let self, !Task.isCancelled, self.steps == resumedSteps, self.phase != .idle else { return }
            self.restoringKey = false
            let waiting = self.checkAwaitingKey
            self.checkAwaitingKey = nil
            if case .value(let key) = result {
                self.active = (provider, model, key)
            } else if case .step = self.phase {
                self.note = "Spotter couldn’t read your \(provider.company) API key, so it can’t check your work, point or find videos this session. Allow access when macOS asks, then resume again."
            }
            // A Next pressed while the key was still coming gets its check now, or moves on if there is none to do.
            if let waiting, self.phase == .step(waiting), self.review == .checking {
                // The step was shown before the key arrived, so it never got its look.
                if self.canCheck { self.point(); self.check(step: waiting) } else { self.advance(from: waiting) }
            } else if self.active != nil, case .step = self.phase {
                self.point()
            }
        }
    }

    /// Throws the saved session away ("Start fresh").
    func discardSaved() {
        if let storeURL { SessionStore.clear(at: storeURL) }
        resumable = nil
    }

    /// Editors with a Restricted Mode: until the learner trusts a folder, its extensions stay off there.
    static let trustingEditors: Set<String> = ["vscode", "cursor", "windsurf"]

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
            var starter = starter
            // The AI wrote its run commands for the subfolder it was told about. If that name has been
            // taken since, put the real one into the file and the steps before the learner sees them.
            let actual = plannedSubfolder.flatMap { planned -> String? in
                FileManager.default.fileExists(atPath: root.appendingPathComponent(planned).path)
                    ? PracticeFiles.nextFolderName(goal: trimmedGoal, in: root) : planned
            }
            if let planned = plannedSubfolder, let actual, actual != planned {
                starter = Planner.Starter(filename: starter.filename,
                                          content: starter.content.replacingOccurrences(of: planned, with: actual))
                steps = steps.map {
                    Planner.Step(text: $0.text.replacingOccurrences(of: planned, with: actual),
                                 why: $0.why.replacingOccurrences(of: planned, with: actual), check: $0.check,
                                 video: $0.video, point: $0.point)
                }
            }
            let saved = try PracticeFiles.write(starter, goal: trimmedGoal, in: root, preferredFolder: actual)
            starterFile = saved.file
            sessionFolder = saved.folder
            lastSaved = PracticeFiles.readSession(folder: saved.folder).map(\.content)
            // Open the main practice folder rather than the new subfolder, so the editor only has to be told
            // to trust it once. Not when that folder is the Desktop or similar: then open just the session.
            // The terminal must start where the AI's run command expects: the main folder when it was told a
            // subfolder (`node <subfolder>/<file>`), the session folder itself when it was not (`node <file>`).
            let workspace = (plannedSubfolder == nil || PracticeFiles.isBroadFolder(root)) ? saved.folder : root
            let opensInEditor = editors?.appURL != nil
            PracticeFiles.open(folder: workspace, file: saved.file, editorApp: editors?.appURL)
            // Give the editor a moment to open the file before looking at the screen.
            let family = Session.trustingEditors.contains(editors?.currentID ?? "")
            show(step: 0, pointAfter: 3.5, note: opensInEditor && family ? Session.trustNote : nil)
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

    /// Restricted Mode is the usual reason an editor shows a practice file without its extensions.
    static let trustNote =
        "No comment colours? Your editor opened this folder in Restricted Mode, which switches extensions off. Click “Restricted Mode” at its bottom-left and choose Trust. They appear at once, and you only do this one time."

    /// The current step as the mascot should read it: what was right last time, then the step and its why.
    var spokenStep: String? {
        guard case .step(let i) = phase, steps.indices.contains(i) else { return nil }
        var parts: [String] = []
        if let praise, !praise.isEmpty { parts.append(praise) }
        parts.append(steps[i].text)
        if !steps[i].why.isEmpty { parts.append(steps[i].why) }
        return SpeechText.joined(parts)
    }

    /// Whether a "Show me a video" button belongs on the current step.
    var offersVideo: Bool { active != nil && extras?.findsVideos == true }

    /// Finds a YouTube video about the current step and opens it at the moment that explains it.
    func findVideo() {
        guard case .step(let index) = phase, steps.indices.contains(index), let active, video != .searching else { return }
        guard let helper = VideoHelper.locate() else {
            video = .failed("Videos need a small free helper first. Get it in Settings, under Videos.")
            return
        }
        let step = steps[index], goal = trimmedGoal
        let query = step.video.isEmpty ? "\(goal) tutorial for beginners" : step.video
        watching?.cancel()
        video = .searching
        watching = Task { [weak self] in
            let outcome: VideoState
            var chosen: (id: String, start: Int, title: String)?
            do {
                let results = try await VideoFinder.search(query, count: 10, helper: helper)
                let shortlist = VideoFinder.shortlist(results, query: query, limit: 3)
                guard !shortlist.isEmpty else { throw VideoError(message: "No suitable videos turned up for this step.") }
                // Transcripts are what let the AI find the right moment; two are enough to choose from.
                var candidates: [VideoCandidate] = []
                for result in shortlist {
                    if Task.isCancelled { return }
                    if let candidate = try? await VideoFinder.details(for: result, helper: helper) { candidates.append(candidate) }
                    if candidates.filter({ !$0.transcript.isEmpty }).count >= 2 { break }
                }
                if candidates.isEmpty {
                    candidates = shortlist.map { VideoCandidate(result: $0, chapters: [], transcript: "") }
                }
                let pick = try await Planner.pickVideo(
                    provider: active.provider, model: active.model, key: active.key,
                    goal: goal, step: step.text, candidates: VideoFinder.promptBlock(candidates))
                // Trust nothing the model returns: it must be one of ours, at a time inside the video.
                let match = candidates.first { $0.result.id == pick.id } ?? candidates[0]
                let inside = match.result.duration > 0 ? min(pick.start, max(match.result.duration - 10, 0)) : pick.start
                let start = match.result.id == pick.id ? max(inside - 4, 0) : 0
                chosen = (match.result.id, start, match.result.title)
                outcome = .playing(pick.reason.isEmpty ? match.result.title : pick.reason)
            } catch {
                outcome = .failed((error as? VideoError)?.message ?? Planner.describe(error))
            }
            guard let self, !Task.isCancelled, self.phase == .step(index) else { return }
            self.video = outcome
            if let chosen { self.playVideo?(chosen.id, chosen.start, chosen.title) }
        }
    }

    /// Lets the window controller say why a video ended up somewhere else.
    func noteVideo(_ message: String) {
        if case .step = phase { video = .playing(message) }
    }

    private func clearVideo() {
        watching?.cancel()
        watching = nil
        video = .idle
    }

    private func show(step index: Int, pointAfter delay: Double = 0, praise: String? = nil, note: String? = nil) {
        clearVideo()
        checking?.cancel()
        review = .none
        self.praise = praise
        self.note = note
        phase = .step(index)
        persist()
        point(after: delay)
    }

    /// Next: first has the AI look at the work, when there is something to look at. Pressing it again
    /// while that is running, or after a "not yet", moves on anyway: the learner is always in charge.
    func next() {
        guard case .step(let i) = phase else { return }
        switch review {
        // Just resumed and the key is still being read: hold this step's check until it arrives, rather
        // than letting Next slip past unchecked. Pressing Next again moves on regardless, as always.
        case .none where restoringKey && steps.indices.contains(i) && steps[i].check:
            review = .checking
            checkAwaitingKey = i
        // Only steps that ask for code are worth a check; explanations go straight on.
        case .none where canCheck && steps.indices.contains(i) && steps[i].check: check(step: i)
        default: advance(from: i)
        }
    }

    func back() {
        guard case .step(let i) = phase, i > 0 else { return }
        stopCelebrating()
        show(step: i - 1)
    }

    /// What the Next button says, given where the check stands.
    func nextLabel(arrow: Bool) -> String {
        guard case .step(let i) = phase else { return "Next" }
        let last = i + 1 == steps.count
        switch review {
        case .checking: return "Skip check"
        case .needsWork, .unchecked: return last ? "Finish anyway" : "Next anyway"
        case .passed: return "Finish"
        case .none: return last ? "Done" : (arrow ? "Next →" : "Next")
        }
    }

    /// Has the AI look at the current step again (after the learner fixed something).
    func checkAgain() {
        guard case .step(let i) = phase, canCheck else { return }
        check(step: i)
    }

    private func advance(from index: Int, praise: String? = nil, note: String? = nil) {
        checking?.cancel()
        if index + 1 < steps.count { show(step: index + 1, praise: praise, note: note) } else { finish(completed: true) }
    }

    // MARK: Checking the work

    /// There is something for the AI to look at: a practice file made this session, or the screen.
    private var canCheck: Bool {
        active != nil && ai?.checksWork == true && (sessionFolder != nil || canSee)
    }

    private func check(step index: Int) {
        guard let active, steps.indices.contains(index) else { return advance(from: index) }
        let step = steps[index].text, goal = trimmedGoal, editor = editors?.currentName
        let folder = sessionFolder, sees = canSee, capture = self.capture
        let isLast = index + 1 == steps.count
        checking?.cancel()
        stopCelebrating()
        // Checking again means the session is live, even if a pass on the last step had retired it.
        persist()
        review = .checking
        checking = Task { [weak self] in
            let files = folder.map { PracticeFiles.readSession(folder: $0) } ?? []
            var image: Planner.Image?
            if sees, let capture {
                image = try? await capture(Planner.imageLimits(provider: active.provider, model: active.model))
            }
            // Nothing readable after all: don't hold the learner up.
            guard !files.isEmpty || image != nil else {
                if let self, !Task.isCancelled, self.phase == .step(index) { self.advance(from: index) }
                return
            }
            let contents = files.map(\.content)
            let outcome: Result<Planner.Verdict, Error>
            do {
                outcome = .success(try await Planner.check(
                    provider: active.provider, model: active.model, key: active.key,
                    goal: goal, step: step, editor: editor, files: files, image: image))
            } catch {
                outcome = .failure(error)
            }
            guard let self, !Task.isCancelled, self.phase == .step(index), self.review == .checking else { return }
            let unchangedOnDisk = !contents.isEmpty && contents == self.lastSaved
            self.lastSaved = contents

            switch outcome {
            case .failure(let error):
                // Never block the learner, but never pretend the step was checked either.
                let reason = "Couldn’t check that step: " + Planner.describe(error)
                if isLast { self.review = .unchecked(reason) } else { self.advance(from: index, note: reason) }
            case .success(let verdict) where !verdict.passed:
                // The AI only sees what is saved. If nothing was saved since last time and it can't see the
                // screen, the likeliest problem is an unsaved file, not wrong code.
                let saveHint = unchangedOnDisk && image == nil
                    ? " Spotter reads the saved file: press Command-S in your editor, then Check again." : ""
                self.review = .needsWork(verdict.feedback + saveHint)
            case .success(let verdict):
                if isLast {
                    self.review = .passed(verdict.feedback)
                    self.celebrate(hold: true)
                    // Every step is done. Leaving now, by any route, must not offer this session again.
                    if let storeURL = self.storeURL { SessionStore.clear(at: storeURL) }
                } else {
                    self.advance(from: index, praise: verdict.feedback)
                    self.celebrate(hold: false)
                }
            }
        }
    }

    // MARK: Pointing

    /// Looks at the screen and points at what the current step is about. Safe to call again at any time.
    /// `force` looks even when the plan said this step has nothing on screen (the learner asked).
    func point(after delay: Double = 0, force: Bool = false) {
        lookDeferred = false
        looking?.cancel()
        pointer = nil
        guard case .step(let index) = phase, steps.indices.contains(index),
              let active, canSee, let capture
        else {
            pointing = .off
            return
        }
        // Explain-only steps: nothing to find, so don't spend a screenshot on them.
        guard force || steps[index].point else {
            pointing = .skipped
            return
        }
        let step = steps[index].text, goal = trimmedGoal, editor = editors?.currentName
        let model = Planner.pointingModel(provider: active.provider, chosen: active.model, lighter: ai?.lighterPointing == true)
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
                guard self?.mayLook?() != false else {
                    if let self, self.phase == .step(index) { self.lookDeferred = true; self.pointing = .off }
                    return
                }
                let image = try await capture(Planner.imageLimits(provider: active.provider, model: model))
                target = try await Planner.locate(
                    provider: active.provider, model: model, key: active.key,
                    goal: goal, step: step, editor: editor, image: image)
                outcome = target.map { .found($0.label) } ?? .nothing
            } catch {
                // The lighter model was refused, not the learner's chosen one: name the setting that fixes it.
                if model != active.model, let status = (error as? Planner.Failure)?.status, status == 403 || status == 404 {
                    outcome = .failed("The lighter pointing model isn’t available on this key. Switch it off in Settings.")
                } else {
                    outcome = .failed(Planner.describe(error))
                }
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
        lookDeferred = false
    }

    /// Turns the glow green to say "that was right". It stays green on the final step until the learner
    /// finishes; otherwise it eases back to the mode's colour after a few seconds.
    private func celebrate(hold: Bool) {
        celebration?.cancel()
        celebrating = true
        guard !hold else { return }
        celebration = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            self.celebrating = false
        }
    }

    private func stopCelebrating() {
        celebration?.cancel()
        celebration = nil
        if celebrating { celebrating = false }
    }

    private func clearReview() {
        stopCelebrating()
        clearVideo()
        checking?.cancel()
        checking = nil
        review = .none
        praise = nil
        note = nil
        lastSaved = []
    }

    // MARK: Leaving

    /// Esc: stop thinking, or close the overlay.
    func escape() {
        if phase == .thinking || isFailed {
            planning?.cancel()
            phase = .idle
            reloadResumable()
            focusTick += 1
        } else {
            finish()
        }
    }

    /// Ends the session. `completed` is true only when the learner pressed through the final step.
    func finish(completed: Bool = false) {
        planning?.cancel()
        clearPointer()
        clearReview()
        sessionFolder = nil
        practice?.reset()
        active = nil
        phase = .idle
        goal = ""
        steps = []
        starter = nil
        starterFile = nil
        summary = ""
        keyRestore?.cancel()
        restoringKey = false
        checkAwaitingKey = nil
        // A session that was finished is done with. One that was left part-way stays saved, to pick up later.
        if completed, let storeURL { SessionStore.clear(at: storeURL) }
        reloadResumable()
        onDismiss(completed)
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
