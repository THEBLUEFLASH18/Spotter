import AppKit
import SwiftUI

/// Where learners want videos to open.
enum VideoDestination: String, CaseIterable, Identifiable {
    /// Spotter's own floating window, which stays on top and can be moved and resized.
    case spotter
    case brave
    case browser

    var id: String { rawValue }
    var title: String {
        switch self {
        case .spotter: return "A floating Spotter window"
        case .brave: return "Brave"
        case .browser: return "My default browser"
        }
    }
}

/// Preferences for the newer extras: the mascot, reading aloud, videos, and the bar's own size.
@MainActor
final class ExtrasSettings: ObservableObject {
    private static let store = UserDefaults.standard

    @Published var showsMascot: Bool { didSet { Self.store.set(showsMascot, forKey: "mascotShown") } }
    /// The mascot's height in points.
    @Published var mascotSize: Double { didSet { Self.store.set(mascotSize, forKey: "mascotSize") } }
    /// Whether the mascot reads each step aloud.
    @Published var readsAloud: Bool { didSet { Self.store.set(readsAloud, forKey: "mascotReadsAloud") } }
    /// Which voice reads aloud: "system" (the Mac's own) or "natural" (the downloaded neural voice).
    @Published var voiceKind: String { didSet { Self.store.set(voiceKind, forKey: "voiceKind") } }
    /// The chosen natural voice, by the name the model gives it. Empty means its default.
    @Published var naturalVoice: String { didSet { Self.store.set(naturalVoice, forKey: "naturalVoice") } }
    /// How fast it speaks: 1 is normal.
    @Published var speechSpeed: Double { didSet { Self.store.set(speechSpeed, forKey: "speechSpeed") } }
    static let speechSpeeds: ClosedRange<Double> = 0.8...1.3
    /// Whether the "Show me a video" button is offered. Off until the learner turns it on.
    @Published var findsVideos: Bool { didSet { Self.store.set(findsVideos, forKey: "videosEnabled") } }
    @Published var videoDestination: VideoDestination {
        didSet { Self.store.set(videoDestination.rawValue, forKey: "videoDestination") }
    }
    /// The bar's width in points when the learner has resized it; nil means the style's own width.
    @Published var barWidth: Double? {
        didSet {
            if let barWidth { Self.store.set(barWidth, forKey: "barWidth") } else { Self.store.removeObject(forKey: "barWidth") }
        }
    }

    static let mascotSizes: ClosedRange<Double> = 70...280
    static let barWidths: ClosedRange<Double> = 360...1000

    init() {
        let store = Self.store
        showsMascot = store.object(forKey: "mascotShown") as? Bool ?? true
        mascotSize = min(max(store.object(forKey: "mascotSize") as? Double ?? 130, Self.mascotSizes.lowerBound), Self.mascotSizes.upperBound)
        readsAloud = store.object(forKey: "mascotReadsAloud") as? Bool ?? true
        voiceKind = store.string(forKey: "voiceKind") == "natural" ? "natural" : "system"
        naturalVoice = store.string(forKey: "naturalVoice") ?? ""
        speechSpeed = min(max(store.object(forKey: "speechSpeed") as? Double ?? 1, Self.speechSpeeds.lowerBound), Self.speechSpeeds.upperBound)
        findsVideos = store.bool(forKey: "videosEnabled")
        videoDestination = store.string(forKey: "videoDestination").flatMap(VideoDestination.init(rawValue:)) ?? .spotter
        barWidth = (store.object(forKey: "barWidth") as? Double).map { min(max($0, Self.barWidths.lowerBound), Self.barWidths.upperBound) }
    }

    // MARK: Brave

    static let braveBundleIDs = ["com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.nightly"]
    static let braveDownloadPage = URL(string: "https://brave.com/download/")!

    /// Where Brave is installed, if it is.
    static var braveURL: URL? {
        braveBundleIDs.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }

    /// Opens a web page in Brave when asked for and available, otherwise in the default browser.
    static func open(_ url: URL, preferBrave: Bool) {
        if preferBrave, let brave = braveURL {
            NSWorkspace.shared.open([url], withApplicationAt: brave, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if error != nil { DispatchQueue.main.async { NSWorkspace.shared.open(url) } }
            }
        } else {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Lets a borderless window be dragged by whatever this sits behind. Controls drawn above it still work.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}
}

/// Remembers where the learner dragged a window, as its top-left corner, and puts it back there.
enum WindowPlacement {
    static func save(_ window: NSWindow, key: String) {
        let frame = window.frame
        UserDefaults.standard.set([Double(frame.minX), Double(frame.maxY)], forKey: key)
    }

    /// The saved top-left corner, if there is one and the window would still be reachable there.
    /// `core` is the part of the window that actually shows something, measured from its top-left corner
    /// (the bar inside its large see-through panel); by default the whole window.
    static func saved(key: String, size: NSSize, core: NSRect? = nil) -> NSPoint? {
        guard let values = UserDefaults.standard.array(forKey: key) as? [Double], values.count == 2 else { return nil }
        let part = core ?? NSRect(origin: .zero, size: size)
        let visible = NSRect(x: values[0] + part.minX, y: values[1] - part.minY - part.height, width: part.width, height: part.height)
        // A good piece of the visible part must be on some screen, or the window would be lost.
        let needWidth = min(80, part.width), needHeight = min(40, part.height)
        let reachable = NSScreen.screens.contains {
            let shown = $0.visibleFrame.intersection(visible)
            return shown.width >= needWidth && shown.height >= needHeight
        }
        return reachable ? NSPoint(x: values[0], y: values[1]) : nil
    }

    static func forget(key: String) { UserDefaults.standard.removeObject(forKey: key) }
}
