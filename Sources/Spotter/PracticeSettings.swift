import AppKit
import SwiftUI

/// The learner's main practice folder. They make it wherever they like and paste its path in;
/// every practice item Spotter creates becomes a subfolder of it.
@MainActor
final class PracticeSettings: ObservableObject {
    /// The saved folder path, or empty when none has been set yet.
    @Published private(set) var path: String
    /// What is being typed or pasted, before it is checked and saved.
    @Published var draft = "" {
        // An old complaint shouldn't linger once the learner starts typing again.
        didSet { if draft != oldValue { problem = nil } }
    }
    /// Run around the folder picker, so the always-on-top overlay can step aside for it.
    var willChoose: () -> Void = {}
    var didChoose: () -> Void = {}
    /// Why the last pasted path wasn't accepted, in plain words.
    @Published private(set) var problem: String?

    static let instructions =
        "Make a folder where you want your practice to live. In Finder, right-click it, hold the Option key and choose “Copy … as Pathname”, then paste it here."

    init() {
        path = UserDefaults.standard.string(forKey: "practiceFolder") ?? ""
    }

    /// The folder to save into, if one is set and still usable.
    var folder: URL? {
        guard !path.isEmpty, case .success(let url) = Self.resolve(path) else { return nil }
        return url
    }

    /// The saved path with the home folder shortened to "~", for display.
    var displayPath: String { (path as NSString).abbreviatingWithTildeInPath }

    /// Checks the pasted path and saves it. Returns false, with `problem` set, when it can't be used.
    @discardableResult
    func saveDraft() -> Bool {
        switch Self.resolve(draft) {
        case .success(let url):
            set(url)
            return true
        case .failure(let failure):
            problem = failure.message
            return false
        }
    }

    /// Forgets anything half-typed and any complaint about it (the learner moved on).
    func reset() {
        draft = ""
        problem = nil
    }

    /// True when a folder was saved before but can no longer be used (moved, deleted, drive unplugged).
    var isMissing: Bool { !path.isEmpty && folder == nil }

    func set(_ url: URL) {
        path = url.path
        UserDefaults.standard.set(path, forKey: "practiceFolder")
        draft = ""
        problem = nil
    }

    /// The standard folder picker, for anyone who would rather click than paste.
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use This Folder"
        panel.message = "Choose the folder where Spotter should keep your practice."
        willChoose()
        defer { didChoose() }
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url { set(url.standardizedFileURL) }
    }

    /// Turns pasted text into a folder. Tries the text as it is first, then with surrounding quotes removed,
    /// then with Terminal-style backslash escapes removed, so a folder whose real name contains a quote or
    /// a backslash is still found.
    nonisolated static func resolve(_ raw: String) -> Result<URL, Planner.Failure> {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return .failure(Planner.Failure(message: "Paste the path of your practice folder first."))
        }

        var candidates = [text]
        let pairs: [(Character, Character)] = [("\"", "\""), ("'", "'"), ("“", "”"), ("‘", "’")]
        if text.count >= 2, let first = text.first, let last = text.last,
           pairs.contains(where: { $0.0 == first && $0.1 == last }) {
            candidates.append(String(text.dropFirst().dropLast()))
        }
        for candidate in candidates where candidate.contains("\\") {
            candidates.append(unescaped(candidate))
        }

        var firstFailure: Planner.Failure?
        for candidate in candidates {
            switch check(candidate) {
            case .success(let url): return .success(url)
            case .failure(let failure): firstFailure = firstFailure ?? failure
            }
        }
        return .failure(firstFailure ?? Planner.Failure(message: "Spotter can’t find that folder."))
    }

    /// Removes shell escaping: every backslash-and-character pair becomes the character.
    nonisolated private static func unescaped(_ text: String) -> String {
        var out = "", escaping = false
        for character in text {
            if escaping { out.append(character); escaping = false }
            else if character == "\\" { escaping = true }
            else { out.append(character) }
        }
        return out
    }

    nonisolated private static func check(_ candidate: String) -> Result<URL, Planner.Failure> {
        var text = candidate
        if text.hasPrefix("file://"), let url = URL(string: text), url.isFileURL { text = url.path }
        text = (text as NSString).expandingTildeInPath
        guard text.hasPrefix("/") else {
            return .failure(Planner.Failure(message: "That doesn’t look like a full folder path. It should start with “/” or “~”."))
        }
        let url = URL(fileURLWithPath: text, isDirectory: true).standardizedFileURL
        var isDirectory: ObjCBool = false
        let manager = FileManager.default
        guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return .failure(Planner.Failure(message: "Spotter can’t find that folder. Check the path, or make the folder first."))
        }
        guard isDirectory.boolValue else {
            return .failure(Planner.Failure(message: "That path is a file. Paste the path of a folder instead."))
        }
        guard manager.isWritableFile(atPath: url.path) else {
            return .failure(Planner.Failure(message: "Spotter isn’t allowed to save into that folder. Pick another one."))
        }
        return .success(url)
    }
}

/// The paste field, a Choose button, and the instructions. Used in Settings and in the coach bar.
struct PracticeFolderField: View {
    @EnvironmentObject var practice: PracticeSettings
    var onSaved: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $practice.draft,
                    prompt: Text(practice.folder != nil ? practice.displayPath : "Paste your practice folder’s path")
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

                FolderButton("Save", enabled: !practice.draft.trimmingCharacters(in: .whitespaces).isEmpty, action: save)
                FolderButton("Choose…") {
                    let before = practice.path
                    practice.choose()
                    if practice.path != before { onSaved() }
                }
            }
            if let problem = practice.problem {
                Text(problem)
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.rose)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func save() {
        if practice.saveDraft() { onSaved() }
    }
}

private struct FolderButton: View {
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
