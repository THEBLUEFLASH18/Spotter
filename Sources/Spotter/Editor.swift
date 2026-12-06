import AppKit
import Combine

/// A code editor Spotter knows by its bundle identifier.
struct Editor: Identifiable, Hashable {
    let id: String
    let name: String
    /// Bundle identifiers, or prefixes ending in "." that cover a family (all JetBrains IDEs, say).
    let bundleIDs: [String]
    /// Terminals are offered as a choice but never picked automatically:
    /// having one open doesn't mean it is where the code is written.
    var autoDetect = true

    /// Apps that share an editor family's prefix but aren't editors.
    private static let notEditors: Set<String> = ["com.jetbrains.toolbox", "com.jetbrains.gateway"]

    func matches(_ bundleID: String) -> Bool {
        guard !Editor.notEditors.contains(bundleID) else { return false }
        return bundleIDs.contains { $0.hasSuffix(".") ? bundleID.hasPrefix($0) : bundleID == $0 }
    }

    static let all: [Editor] = [
        Editor(id: "vscode", name: "VS Code", bundleIDs: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium"]),
        Editor(id: "cursor", name: "Cursor", bundleIDs: ["com.todesktop.230313mzl4w4u92"]),
        Editor(id: "windsurf", name: "Windsurf", bundleIDs: ["com.exafunction.windsurf"]),
        Editor(id: "xcode", name: "Xcode", bundleIDs: ["com.apple.dt.Xcode"]),
        Editor(id: "jetbrains", name: "JetBrains IDE", bundleIDs: ["com.jetbrains."]),
        Editor(id: "android-studio", name: "Android Studio", bundleIDs: ["com.google.android.studio"]),
        Editor(id: "zed", name: "Zed", bundleIDs: ["dev.zed.Zed", "dev.zed.Zed-Preview"]),
        Editor(id: "sublime", name: "Sublime Text", bundleIDs: ["com.sublimetext.4", "com.sublimetext.3"]),
        Editor(id: "nova", name: "Nova", bundleIDs: ["com.panic.Nova"]),
        Editor(id: "visual-studio", name: "Visual Studio", bundleIDs: ["com.microsoft.visual-studio"]),
        Editor(id: "rstudio", name: "RStudio", bundleIDs: ["com.rstudio.desktop"]),
        Editor(id: "arduino", name: "Arduino IDE", bundleIDs: ["cc.arduino.IDE2"]),
        Editor(id: "terminal", name: "Terminal (Vim, Neovim…)",
               bundleIDs: ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty"],
               autoDetect: false),
    ]

    /// Whether an app is any editor or terminal Spotter knows, hand-picked ones included.
    static func isKnown(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return all.contains { $0.matches(bundleID) }
    }

    /// Whether the screen-edge glow and the highlights belong on screen right now. With the setting on they
    /// show only while the learner is in Spotter (its bar or one of its windows) or in an editor, so they
    /// never sit on top of a browser or anything else.
    /// When Spotter doesn't know the learner's editor (none noticed yet, or "Other" chosen) they stay on
    /// everywhere, since hiding them would hide them over the very app the learner codes in.
    static func overlayBelongs(onlyOverEditor: Bool, editorKnown: Bool, frontBundleID: String?, spotterIsFront: Bool, barHasFocus: Bool) -> Bool {
        !onlyOverEditor || !editorKnown || spotterIsFront || barHasFocus || isKnown(frontBundleID)
    }

    static func detectable(_ bundleID: String?) -> Editor? {
        guard let bundleID else { return nil }
        return all.first { $0.autoDetect && $0.matches(bundleID) }
    }
}

/// Which editor the learner codes in: chosen by hand, or noticed automatically from the apps in use.
/// Detection only reads which apps are running, which needs no permission.
@MainActor
final class EditorSettings: ObservableObject {
    static let automatic = "auto"
    /// The editor isn't listed, or the learner would rather not say: the AI is told nothing.
    static let none = "none"

    /// `automatic`, or an `Editor.id`.
    @Published var choice: String {
        didSet { UserDefaults.standard.set(choice, forKey: "editor") }
    }
    /// The editor most recently in front, when one has been seen.
    @Published private(set) var detected: Editor?
    /// JetBrains IDEs share one entry, so keep the real app name ("PyCharm") for display.
    @Published private(set) var detectedAppName: String?
    private var detectedAppURL: URL?
    /// The last app seen for each editor entry, so a hand-picked family (JetBrains) still resolves to a real app.
    private var seenApps: [String: (url: URL, name: String)] = [:]

    private var observer: NSObjectProtocol?

    init(observe: Bool = true) {
        let saved = UserDefaults.standard.string(forKey: "editor")
        if let saved, saved == Self.none || Editor.all.contains(where: { $0.id == saved }) {
            choice = saved
        } else {
            choice = Self.automatic
        }
        guard observe else { return }

        let workspace = NSWorkspace.shared
        // Start with whatever is already open: the app in front if it is an editor, else any running one.
        let running = [workspace.frontmostApplication].compactMap { $0 } + workspace.runningApplications
        if let app = running.first(where: { Self.editor(for: $0) != nil }) { note(app) }

        observer = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if let app { self?.note(app) } }
        }
    }

    /// Only ordinary Dock apps count, which rules out helper processes and menu bar agents.
    private static func editor(for app: NSRunningApplication) -> Editor? {
        guard app.activationPolicy == .regular else { return nil }
        return Editor.detectable(app.bundleIdentifier)
    }

    private func note(_ app: NSRunningApplication) {
        guard let editor = Self.editor(for: app) else { return }
        detected = editor
        detectedAppName = editor.id == "jetbrains" ? (app.localizedName ?? editor.name) : editor.name
        detectedAppURL = app.bundleURL
        if let url = app.bundleURL { seenApps[editor.id] = (url, app.localizedName ?? editor.name) }
    }

    var isAutomatic: Bool { choice == Self.automatic }

    /// The app a practice file will open in, with its name. Nil when no editor can be found,
    /// in which case the file is shown in Finder instead.
    var openTarget: (url: URL, name: String)? {
        if isAutomatic {
            guard let detectedAppURL, let detectedAppName else { return nil }
            return (detectedAppURL, detectedAppName)
        }
        guard let editor = Editor.all.first(where: { $0.id == choice }), editor.id != "terminal" else { return nil }
        let manager = FileManager.default
        if let seen = seenApps[editor.id], manager.fileExists(atPath: seen.url.path) { return seen }
        // Not seen in front yet: is one running, or installed under an exact identifier?
        if let app = NSWorkspace.shared.runningApplications.first(where: {
            $0.activationPolicy == .regular && $0.bundleIdentifier.map(editor.matches) == true
        }), let url = app.bundleURL {
            return (url, app.localizedName ?? editor.name)
        }
        if let url = editor.bundleIDs.lazy
            .filter({ !$0.hasSuffix(".") })
            .compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) })
            .first {
            return (url, editor.name)
        }
        return nil
    }

    var appURL: URL? { openTarget?.url }

    /// Which entry in `Editor.all` is in use, whether picked by hand or detected.
    var currentID: String? {
        if isAutomatic { return detected?.id }
        return Editor.all.contains { $0.id == choice } ? choice : nil
    }

    /// Comment tags the learner's editor colours (via the Better Comments extension), if it has any.
    var commentTags: [CommentTag] {
        let id = currentID
        if let cache = tagCache, cache.id == id, Date().timeIntervalSince(cache.at) < 10 { return cache.tags }
        let tags = CommentStyle.tags(editorID: id)
        tagCache = (id, tags, Date())
        return tags
    }
    /// Looked up at most every ten seconds; it reads a folder listing and a settings file.
    private var tagCache: (id: String?, tags: [CommentTag], at: Date)?

    /// The editor name to show and to tell the AI about, or nil when none is known.
    var currentName: String? {
        if isAutomatic { return detectedAppName }
        guard let editor = Editor.all.first(where: { $0.id == choice }) else { return nil }
        return editor.id == "terminal" ? "a terminal editor" : editor.name
    }
}
