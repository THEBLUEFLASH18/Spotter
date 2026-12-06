import Foundation

/// Tokens used by a kind of AI call, as the provider reported them.
struct TokenUse: Equatable {
    var input = 0
    var output = 0
    var calls = 0
}

/// Keeps count of the tokens each AI call really used, so the cost of a session is known, not guessed.
/// The counts for this launch show in Settings; every call is also added as one line to a small log file.
/// Only numbers, the kind of call and the model name are recorded: never the goal, code, screen or key.
@MainActor
final class UsageLog: ObservableObject {
    static let shared = UsageLog(fileURL: UsageLog.defaultURL)

    enum Kind: String, CaseIterable {
        case plan, pointing, check, video

        var title: String {
            switch self {
            case .plan: return "Planning"
            case .pointing: return "Pointing"
            case .check: return "Checking work"
            case .video: return "Picking videos"
            }
        }
    }

    /// Totals since Spotter was opened.
    @Published private(set) var totals: [Kind: TokenUse] = [:]
    private let fileURL: URL?
    /// The log starts over when it passes this size.
    static let maxBytes = 512 * 1024

    init(fileURL: URL? = nil) { self.fileURL = fileURL }

    static var defaultURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("Spotter/usage.csv")
    }

    var logURL: URL? { fileURL }

    var total: TokenUse {
        totals.values.reduce(into: TokenUse()) { $0.input += $1.input; $0.output += $1.output; $0.calls += $1.calls }
    }

    func record(kind: Kind, model: String, input: Int, output: Int, at date: Date = Date()) {
        var use = totals[kind] ?? TokenUse()
        use.input += input
        use.output += output
        use.calls += 1
        totals[kind] = use
        guard let fileURL else { return }
        let line = "\(ISO8601DateFormatter().string(from: date)),\(kind.rawValue),\(model.replacingOccurrences(of: ",", with: " ")),\(input),\(output)\n"
        Self.append(line, to: fileURL)
    }

    private static func append(_ line: String, to url: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil
        if size == nil || (size ?? 0) > maxBytes {
            try? Data(("when,kind,model,input_tokens,output_tokens\n" + line).utf8).write(to: url, options: .atomic)
            return
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
    }

    /// Reads the token counts out of a provider's reply. Input includes anything read from or written to
    /// the provider's cache; output includes the model's hidden thinking, which is billed as output. "model" is the one that answered, when named.
    nonisolated static func parse(provider: AIProvider, data: Data) -> (input: Int, output: Int, model: String?)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let usage = root["usage"] as? [String: Any] else { return nil }
        func number(_ key: String) -> Int { (usage[key] as? NSNumber)?.intValue ?? 0 }
        let input: Int
        switch provider {
        case .claude: input = number("input_tokens") + number("cache_creation_input_tokens") + number("cache_read_input_tokens")
        case .openai: input = number("input_tokens")
        }
        let output = number("output_tokens")
        return input == 0 && output == 0 ? nil : (input, output, root["model"] as? String)
    }
}
