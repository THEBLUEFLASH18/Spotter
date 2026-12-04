import Foundation

/// A comment tag an editor extension colours, such as "!" or "todo", and what Spotter uses it for.
struct CommentTag: Equatable {
    let tag: String
    let meaning: String
}

/// Finds the Better Comments extension (aaron-bond.better-comments) in VS Code and its relatives, and reads
/// which tags it colours, so practice files can be written with comments the learner's editor highlights.
enum CommentStyle {
    static let extensionPrefix = "aaron-bond.better-comments-"

    /// What each standard tag is for. A learner's custom tags without an entry here are left for the AI to
    /// use as plain highlights.
    static let meanings: [String: String] = [
        "!": "a warning or a common mistake to avoid",
        "?": "a question for the learner to think about",
        "todo": "code the learner must write here",
        "*": "a key idea worth remembering",
    ]
    /// Better Comments' own defaults, used when neither the settings nor the extension can be read.
    static let defaultTags = ["!", "?", "//", "todo", "*"]

    /// Where each product keeps its extensions and its user settings, relative to the home folder.
    /// The two always go together: tags set in one product must not be applied to another.
    private static let locations: [String: [(extensions: String, settings: String)]] = [
        "vscode": [
            (".vscode/extensions", "Library/Application Support/Code/User/settings.json"),
            (".vscode-insiders/extensions", "Library/Application Support/Code - Insiders/User/settings.json"),
            (".vscode-oss/extensions", "Library/Application Support/VSCodium/User/settings.json"),
        ],
        "cursor": [(".cursor/extensions", "Library/Application Support/Cursor/User/settings.json")],
        "windsurf": [(".windsurf/extensions", "Library/Application Support/Windsurf/User/settings.json")],
    ]

    /// The tags to use for the given editor, or an empty list when the extension isn't installed there.
    static func tags(editorID: String?, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [CommentTag] {
        guard let editorID, let places = locations[editorID] else { return [] }
        let manager = FileManager.default

        // Find the first product of this family that has the extension, newest version if there are several.
        var found: (folder: URL, settings: URL)?
        for place in places {
            let folder = home.appendingPathComponent(place.extensions)
            let names = (try? manager.contentsOfDirectory(atPath: folder.path)) ?? []
            let newest = names.filter { $0.hasPrefix(extensionPrefix) }
                .max { $0.compare($1, options: .numeric) == .orderedAscending }
            if let newest {
                found = (folder.appendingPathComponent(newest), home.appendingPathComponent(place.settings))
                break
            }
        }
        guard let found else { return [] }

        // The learner's own tags win; then the extension's defaults; then the ones we know.
        let names = customTags(settingsAt: found.settings)
            ?? packagedTags(at: found.folder.appendingPathComponent("package.json"))
            ?? defaultTags

        return names
            .map { $0.trimmingCharacters(in: .whitespaces) }
            // "//" strikes a comment through, which is for crossing code out, not for teaching.
            .filter { !$0.isEmpty && $0 != "//" && $0.count <= 12 }
            .prefix(8)
            .map { CommentTag(tag: $0, meaning: meanings[$0.lowercased()] ?? "a highlight") }
    }

    /// One line for the AI, e.g. `Comment tags: "!" = a warning…; "todo" = code the learner must write here`.
    static func promptLine(_ tags: [CommentTag]) -> String? {
        guard !tags.isEmpty else { return nil }
        return "Comment tags: " + tags.map { "\"\($0.tag)\" = \($0.meaning)" }.joined(separator: "; ")
    }

    // MARK: Reading the editor's files

    private static func tagNames(_ value: Any?) -> [String]? {
        guard let list = value as? [[String: Any]] else { return nil }
        let names = list.compactMap { $0["tag"] as? String }
        return names.isEmpty ? nil : names
    }

    /// `better-comments.tags` from the user's settings.json, which may contain comments and trailing commas.
    static func customTags(settingsAt url: URL) -> [String]? {
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let object = try? JSONSerialization.jsonObject(with: Data(strippingJSONComments(text).utf8)) as? [String: Any]
        else { return nil }
        return tagNames(object["better-comments.tags"])
    }

    private static func packagedTags(at url: URL) -> [String]? {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let properties = ((root["contributes"] as? [String: Any])?["configuration"] as? [String: Any])?["properties"] as? [String: Any]
        else { return nil }
        return tagNames((properties["better-comments.tags"] as? [String: Any])?["default"])
    }

    /// VS Code settings are "JSON with comments": drops // and /* */ comments and trailing commas,
    /// leaving anything inside strings alone.
    static func strippingJSONComments(_ text: String) -> String {
        var out = ""
        var inString = false, escaped = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inString {
                out.append(c)
                if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false }
                i += 1
            } else if c == "\"" {
                inString = true
                out.append(c)
                i += 1
            } else if c == "/", i + 1 < chars.count, chars[i + 1] == "/" {
                while i < chars.count, !chars[i].isNewline { i += 1 }
            } else if c == "/", i + 1 < chars.count, chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count, !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                i = min(i + 2, chars.count)
            } else if c == "," {
                // Skip the comma if only whitespace or comments separate it from a closing bracket.
                var j = i + 1
                scan: while j < chars.count {
                    if chars[j].isWhitespace { j += 1; continue }
                    if chars[j] == "/", j + 1 < chars.count, chars[j + 1] == "/" {
                        while j < chars.count, !chars[j].isNewline { j += 1 }
                        continue
                    }
                    if chars[j] == "/", j + 1 < chars.count, chars[j + 1] == "*" {
                        j += 2
                        while j + 1 < chars.count, !(chars[j] == "*" && chars[j + 1] == "/") { j += 1 }
                        j = min(j + 2, chars.count)
                        continue
                    }
                    break scan
                }
                if j < chars.count, chars[j] == "}" || chars[j] == "]" { i += 1 } else { out.append(c); i += 1 }
            } else {
                out.append(c)
                i += 1
            }
        }
        return out
    }
}
