import AppKit

/// Saves a starter file the AI wrote and opens it in the learner's editor.
/// The file name and content come from a model, so both are checked before anything touches the disk.
enum PracticeFiles {
    static let maxBytes = 200_000

    /// Plain source and text files only: nothing that runs when double-clicked.
    static let allowedExtensions: Set<String> = [
        "py", "js", "mjs", "ts", "tsx", "jsx", "swift", "java", "kt", "c", "h", "cpp", "hpp", "cc", "cs", "go", "rs",
        "rb", "php", "html", "css", "scss", "sql", "r", "lua", "dart", "ino", "ex", "exs", "hs", "scala", "m",
        "md", "txt", "json", "yaml", "yml", "toml", "xml", "csv",
    ]

    /// Reduces a model-supplied name to one safe file name: no folders, no hidden files, a known extension.
    static func safeName(_ raw: String) -> String {
        let last = raw.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? ""
        // Spaces become dashes: a file name with a space breaks an unquoted terminal command.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        var name = String(last.trimmingCharacters(in: .whitespaces).unicodeScalars.map {
            allowed.contains($0) ? Character($0) : ($0 == " " ? "-" : "_")
        })
        .trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        if name.isEmpty { name = "practice" }

        var ext = (name as NSString).pathExtension.lowercased()
        var stem = (name as NSString).deletingPathExtension.trimmingCharacters(in: CharacterSet(charactersIn: "-_. "))
        if stem.isEmpty { stem = "practice" }
        if !allowedExtensions.contains(ext) {
            // Keep the unfamiliar ending visible in the name, but save as plain text.
            if !ext.isEmpty { stem += "_\(ext)" }
            ext = "txt"
        }
        return "\(String(stem.prefix(60))).\(ext)"
    }

    /// A short folder name for one session, e.g. "2026-12-04 learn-python-loops".
    static func folderName(goal: String, date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let words = goal.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        // Name the folder after the topic ("sets"), not the request ("i-want-to-learn-about").
        let topic = words.filter { !fillerWords.contains($0) }
        let slug = String((topic.isEmpty ? words : topic).prefix(4).joined(separator: "-").prefix(40))
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        // No spaces anywhere: a path with a space breaks when pasted into a terminal unquoted.
        return slug.isEmpty ? formatter.string(from: date) : "\(formatter.string(from: date))-\(slug)"
    }

    private static let fillerWords: Set<String> = [
        "i", "we", "me", "my", "you", "want", "wanna", "would", "like", "need", "to", "learn", "learning", "teach",
        "practice", "practise", "practicing", "help", "about", "how", "do", "does", "the", "a", "an", "with", "on",
        "in", "of", "for", "please", "can", "could", "some", "get", "know", "what", "is", "are", "start", "started",
        "using", "use", "and", "work", "works", "understand", "show", "explain", "let", "s", "more", "better",
    ]

    /// The session folder name that `write` will use next for this goal: the base name, or with a number
    /// added when that folder already exists.
    static func nextFolderName(goal: String, in root: URL) -> String {
        let base = folderName(goal: goal)
        var name = base
        var counter = 2
        while FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path), counter < 1000 {
            name = "\(base)-\(counter)"
            counter += 1
        }
        return name
    }

    /// Writes the starter into its own subfolder of the learner's practice folder and returns (folder, file).
    /// Never overwrites.
    /// `preferredFolder` is the subfolder name already promised to the AI; it is used if still free.
    static func write(
        _ starter: Planner.Starter, goal: String, in root: URL, preferredFolder: String? = nil
    ) throws -> (folder: URL, file: URL) {
        let data = Data(starter.content.utf8)
        guard !data.isEmpty, data.count <= maxBytes else {
            throw Planner.Failure(message: "The practice file was empty or too large to save.")
        }
        let manager = FileManager.default
        // Each session gets a folder of its own, so the file always keeps the name the learner was shown.
        var name = nextFolderName(goal: goal, in: root)
        if let preferredFolder, !preferredFolder.isEmpty, !preferredFolder.contains("/"),
           !manager.fileExists(atPath: root.appendingPathComponent(preferredFolder).path) {
            name = preferredFolder
        }
        let folder = root.appendingPathComponent(name, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(safeName(starter.filename))
        // The result must still be inside the session folder, whatever the name was.
        guard file.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path + "/") else {
            throw Planner.Failure(message: "The practice file had an unusable name.")
        }
        try data.write(to: file, options: .withoutOverwriting)
        return (folder, file)
    }

    /// Opens the folder and file in the chosen editor. With no editor to hand, the file is only shown in
    /// Finder: a model-written file must never go to whatever app happens to be the default for its type
    /// (a browser would render .html, a launcher could run .py).
    /// `folder` should be the learner's main practice folder: opening that same folder every time means the
    /// editor is asked to trust it once, instead of treating each new session folder as unknown.
    @MainActor
    static func open(folder: URL, file: URL, editorApp: URL?) {
        guard let editorApp, FileManager.default.fileExists(atPath: editorApp.path) else {
            NSWorkspace.shared.activateFileViewerSelecting([file])
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([folder, file], withApplicationAt: editorApp, configuration: configuration) { _, error in
            if error != nil {
                DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            }
        }
    }

    /// True for the home folder, Desktop, Documents, Downloads or a whole volume: places that hold far more
    /// than practice, which an editor should not be asked to open and trust in one go.
    static func isBroadFolder(_ url: URL) -> Bool {
        let manager = FileManager.default
        let path = url.standardizedFileURL.path
        var broad = [manager.homeDirectoryForCurrentUser]
        for directory in [FileManager.SearchPathDirectory.desktopDirectory, .documentDirectory, .downloadsDirectory] {
            broad += manager.urls(for: directory, in: .userDomainMask)
        }
        if broad.contains(where: { $0.standardizedFileURL.path == path }) { return true }
        return path == "/" || (path.hasPrefix("/Volumes/") && path.split(separator: "/").count <= 2)
    }

    /// The learner's files for one session, as text, for the AI to check. Small source files only.
    static func readSession(folder: URL, maxFiles: Int = 6, maxBytesEach: Int = 20_000, maxTotal: Int = 40_000) -> [(name: String, content: String)] {
        let manager = FileManager.default
        let names = ((try? manager.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
        var out: [(String, String)] = []
        var total = 0
        for name in names where !name.hasPrefix(".") && allowedExtensions.contains((name as NSString).pathExtension.lowercased()) {
            let url = folder.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue,
                  let data = try? Data(contentsOf: url), data.count <= maxBytesEach, total + data.count <= maxTotal,
                  let text = String(data: data, encoding: .utf8)
            else { continue }
            out.append((name, text))
            total += data.count
            if out.count >= maxFiles { break }
        }
        return out
    }
}
