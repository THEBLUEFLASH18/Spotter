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
    case step(Int)
}

@MainActor
final class Session: ObservableObject {
    @Published var direction: Direction {
        didSet { UserDefaults.standard.set(direction.rawValue, forKey: "direction") }
    }
    @Published var goal = ""
    @Published var phase: Phase = .idle
    @Published var steps: [String] = []
    /// Bumped whenever the text field should take focus again.
    @Published var focusTick = 0

    var onDismiss: () -> Void = {}
    private var planning: Task<Void, Never>?

    init(direction: Direction? = nil, goal: String = "", phase: Phase = .idle) {
        let saved = UserDefaults.standard.string(forKey: "direction").flatMap(Direction.init(rawValue:))
        self.direction = direction ?? saved ?? .signal
        self.goal = goal
        self.phase = phase
        if case .step = phase { steps = Session.placeholderSteps }
    }

    var trimmedGoal: String { goal.trimmingCharacters(in: .whitespacesAndNewlines) }

    func start() {
        guard phase == .idle, !trimmedGoal.isEmpty else { return }
        phase = .thinking
        planning = Task { [weak self] in
            // Placeholder for the real planner: no model is wired up yet.
            try? await Task.sleep(for: .seconds(2.4))
            guard let self, !Task.isCancelled else { return }
            self.steps = Session.placeholderSteps
            self.phase = .step(0)
        }
    }

    func next() {
        guard case .step(let i) = phase else { return }
        if i + 1 < steps.count { phase = .step(i + 1) } else { finish() }
    }

    func back() {
        guard case .step(let i) = phase, i > 0 else { return }
        phase = .step(i - 1)
    }

    /// Esc: stop thinking, or close the overlay.
    func escape() {
        if phase == .thinking {
            planning?.cancel()
            phase = .idle
            focusTick += 1
        } else {
            finish()
        }
    }

    func finish() {
        planning?.cancel()
        phase = .idle
        goal = ""
        steps = []
        onDismiss()
    }

    /// Sample session from the design file. Backticks mark inline code.
    static let placeholderSteps = [
        "Open patients.py and read `has_allergy` from top to bottom. Say out loud what it returns for one patient.",
        "Find `has_allergy` in patients.py. It compares the drug name exactly, so “Penicillin” won’t match “penicillin”.",
        "Pick one form to compare in. Lowercase is the usual choice: `drug.lower()`.",
        "The list needs the same treatment. Lowercase each entry in `patient.allergies` before you compare.",
        "Run it with `has_allergy(patients[0], \"Penicillin\")`. It should now return `True`.",
        "Add a test in test_patients.py for mixed capitals, then delete the `TODO` comment.",
    ]
}
