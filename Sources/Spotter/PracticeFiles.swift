import AppKit

/// Saves a starter file the AI wrote and opens it in the learner's editor.
/// The file name and content come from a model, so both are checked before anything touches the disk.
enum PracticeFiles {
    /// Visible in Finder, and outside the folders macOS guards with permission prompts.
    static var root: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Spotter Practice", isDirectory: true)
    }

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
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._- "))
        var name = String(last.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
        if name.isEmpty { name = "practice" }

        var ext = (name as NSString).pathExtension.lowercased()
        var stem = (name as NSString).deletingPathExtension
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
            .prefix(5)
            .joined(separator: "-")
        let slug = String(words.prefix(40))
        return slug.isEmpty ? formatter.string(from: date) : "\(formatter.string(from: date)) \(slug)"
    }

    /// Writes the starter into its own session folder and returns (folder, file). Never overwrites.
    static func write(_ starter: Planner.Starter, goal: String, in root: URL = PracticeFiles.root) throws -> (folder: URL, file: URL) {
        let data = Data(starter.content.utf8)
        guard !data.isEmpty, data.count <= maxBytes else {
            throw Planner.Failure(message: "The practice file was empty or too large to save.")
        }
        let manager = FileManager.default
        // Each session gets a folder of its own, so the file always keeps the name the learner was shown.
        let base = folderName(goal: goal)
        var folder = root.appendingPathComponent(base, isDirectory: true)
        var counter = 2
        while manager.fileExists(atPath: folder.path), counter < 1000 {
            folder = root.appendingPathComponent("\(base) \(counter)", isDirectory: true)
            counter += 1
        }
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
}
