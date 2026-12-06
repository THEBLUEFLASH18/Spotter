import Foundation

/// A session in progress, written to disk after every change so it survives Spotter being quit,
/// crashing, or the Mac restarting. It holds the goal and the steps; never the API key.
struct SavedSession: Codable, Equatable {
    struct Step: Codable, Equatable {
        var text: String
        var why: String
        var check: Bool
        var video: String
        /// Missing in sessions saved before 0.9, which pointed at every step.
        var point: Bool?
    }
    struct Starter: Codable, Equatable {
        var filename: String
        var content: String
    }

    var version = 1
    var goal: String
    var mode: String
    var steps: [Step]
    /// The step that was showing (0-based).
    var index: Int
    var summary: String
    /// Set when the practice-file offer was showing and had not been answered yet.
    var starter: Starter?
    /// The practice folder for this session and the file in it, when one was created.
    var sessionFolder: String?
    var starterFile: String?
    var plannedSubfolder: String?
    /// Which AI planned it ("claude" / "openai"), or nil for sample steps.
    var provider: String?
    var model: String?
    var savedAt: Date
}

enum SessionStore {
    /// Sessions older than this are not offered again: the code they were about has likely moved on.
    static let maxAge: TimeInterval = 30 * 24 * 3600

    static var defaultURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("Spotter/session.json")
    }

    /// Writes the session in one step, so a crash mid-write can't leave half a file.
    static func save(_ session: SavedSession, to url: URL = defaultURL) {
        guard !session.steps.isEmpty else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(session) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// The saved session, if there is a usable one: readable, not empty, not too old.
    static func load(from url: URL = defaultURL, now: Date = Date()) -> SavedSession? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var session = try? decoder.decode(SavedSession.self, from: data),
              session.version == 1, !session.steps.isEmpty,
              !session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              now.timeIntervalSince(session.savedAt) < maxAge
        else { return nil }
        session.index = min(max(session.index, 0), session.steps.count - 1)
        return session
    }

    static func clear(at url: URL = defaultURL) {
        try? FileManager.default.removeItem(at: url)
    }

    /// "just now", "20 minutes ago", "yesterday", "3 days ago".
    static func age(of session: SavedSession, now: Date = Date()) -> String {
        let seconds = max(now.timeIntervalSince(session.savedAt), 0)
        switch seconds {
        case ..<90: return "just now"
        case ..<3600: return "\(Int(seconds / 60)) minutes ago"
        case ..<7200: return "an hour ago"
        case ..<86_400: return "\(Int(seconds / 3600)) hours ago"
        case ..<172_800: return "yesterday"
        default: return "\(Int(seconds / 86_400)) days ago"
        }
    }
}
