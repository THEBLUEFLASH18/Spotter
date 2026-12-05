import SwiftUI

/// The two colours everything glows in. Each learning mode has its own pair.
struct Accent: Equatable {
    let primary: Color
    let secondary: Color

    static let practice = Accent(primary: Color(hex: 0x3EF2B0), secondary: Color(hex: 0x2BC4FF))
    static let learn = Accent(primary: Color(hex: 0xFFD84D), secondary: Color(hex: 0xFFA53D))
    /// "That's right": a plain green, distinct from every mode's own colours.
    static let correct = Accent(primary: Color(hex: 0x4ADE80), secondary: Color(hex: 0x22C55E))
    static let rebuild = Accent(primary: Color(hex: 0xFF5D5D), secondary: Color(hex: 0xFF9A4D))
}

/// How much the learner already knows, which decides how much Spotter teaches before it asks them to do.
/// They sit on one line from "explain everything" to "just exercises".
enum Mode: String, CaseIterable, Identifiable {
    /// New to me: teach it from the start.
    case learn
    /// I knew this once: a quick recap, then exercises that climb from easy to hard.
    case rebuild
    /// I know it: exercises with little explanation.
    case practice

    var id: String { rawValue }

    var title: String {
        switch self {
        case .learn: return "Learn"
        case .rebuild: return "Rebuild"
        case .practice: return "Practice"
        }
    }

    var blurb: String {
        switch self {
        case .learn: return "New to me. Teach it from the start."
        case .rebuild: return "I’ve forgotten. Recap, then easy to hard."
        case .practice: return "I know it. Just exercises."
        }
    }

    var accent: Accent {
        switch self {
        case .learn: return .learn
        case .rebuild: return .rebuild
        case .practice: return .practice
        }
    }

    /// Teaching takes more steps than drilling.
    var maxSteps: Int {
        switch self {
        case .learn: return 12
        case .rebuild: return 10
        case .practice: return 8
        }
    }

    /// The line added to the request, matched by the "Modes" section of the instructions.
    var promptLine: String { "Mode: \(rawValue)" }
}
