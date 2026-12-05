import AppKit
import SwiftUI

/// The mascot's animation frames and poses, cut from the owner's own artwork (see scripts/make-mascot-frames.py).
/// Loaded once from the app's Resources/Mascot folder, or from assets/Mascot when run from the source tree.
final class MascotAssets {
    static let shared = MascotAssets()

    private struct Manifest: Decodable {
        struct Animation: Decodable { let frames: Int; let loop: Bool? }
        let fps: Double
        let canvas: [Int]
        let animations: [String: Animation]
        let stills: [String: String]
    }

    let fps: Double
    private(set) var animations: [String: [NSImage]] = [:]
    private(set) var stills: [String: NSImage] = [:]
    var isAvailable: Bool { !animations.isEmpty || !stills.isEmpty }

    static var folder: URL? {
        let manager = FileManager.default
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Mascot"), manager.fileExists(atPath: bundled.path) {
            return bundled
        }
        // Development builds: Sources/Spotter/Mascot.swift -> ../../assets/Mascot
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let local = source.appendingPathComponent("assets/Mascot")
        return manager.fileExists(atPath: local.path) ? local : nil
    }

    private init() {
        guard let folder = MascotAssets.folder,
              let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
        else {
            fps = 12
            return
        }
        fps = manifest.fps > 0 ? manifest.fps : 12
        for (name, animation) in manifest.animations {
            let frames = (0..<max(animation.frames, 0)).compactMap { index in
                NSImage(contentsOf: folder.appendingPathComponent(name).appendingPathComponent(String(format: "%03d.png", index)))
            }
            if !frames.isEmpty { animations[name] = frames }
        }
        for (name, file) in manifest.stills {
            // File names come from our own manifest, but never follow one out of the folder.
            guard !file.contains("/"), let image = NSImage(contentsOf: folder.appendingPathComponent(file)) else { continue }
            stills[name] = image
        }
    }
}

/// What the mascot is doing, decided from what Spotter is doing.
enum MascotMood: Equatable {
    /// Waiting for a goal: sitting on the bench.
    case resting
    /// A step is showing: standing ready.
    case ready
    /// Spotter is thinking, checking or looking: working out.
    case lifting
    /// A step was right.
    case hurray
    /// A session just finished: a little dance.
    case dancing
}

struct MascotView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var extras: ExtrasSettings
    @EnvironmentObject var narrator: Narrator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set by the window controller for a few seconds after a session ends.
    let dancing: Bool
    var onTap: () -> Void = {}

    private let assets = MascotAssets.shared

    var mood: MascotMood {
        if dancing { return .dancing }
        if session.celebrating { return .hurray }
        if session.phase == .thinking || session.review == .checking || session.pointing == .looking || session.video == .searching {
            return .lifting
        }
        if case .step = session.phase { return .ready }
        if session.phase == .starter { return .ready }
        return .resting
    }

    var body: some View {
        let size = CGFloat(extras.mascotSize)
        ZStack {
            WindowDragArea()
            figure
                .frame(width: size, height: size)
                .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .help("Drag me anywhere. Click to hear the step again, or to stop.")
        .accessibilityElement()
        .accessibilityLabel(label)
        .animation(Theme.calm(0.25), value: mood)
    }

    private var label: String {
        switch mood {
        case .resting: return "Spotter’s mascot, resting"
        case .ready: return "Spotter’s mascot, ready"
        case .lifting: return "Spotter’s mascot, working out while Spotter thinks"
        case .hurray: return "Spotter’s mascot, celebrating: that step was right"
        case .dancing: return "Spotter’s mascot, dancing"
        }
    }

    @ViewBuilder
    private var figure: some View {
        switch mood {
        case .resting:
            still("rest") ?? loop("idle", motion: .none)
        case .ready:
            // A gentle bob while it is reading to you.
            loop("idle", motion: narrator.isSpeaking ? .talk : .none)
        case .lifting:
            loop("curl", motion: .none)
        case .hurray:
            Jump { still("hurray") ?? loop("idle", motion: .none) }
        case .dancing:
            loop("idle", motion: .dance)
        }
    }

    private enum Motion { case none, talk, dance }

    private func still(_ name: String) -> AnyView? {
        assets.stills[name].map { AnyView(Image(nsImage: $0).resizable().interpolation(.high).scaledToFit()) }
    }

    private func loop(_ name: String, motion: Motion) -> AnyView {
        guard let frames = assets.animations[name] ?? assets.animations.values.first, !frames.isEmpty else {
            return still("rest") ?? AnyView(EmptyView())
        }
        if reduceMotion {
            return AnyView(Image(nsImage: frames[0]).resizable().interpolation(.high).scaledToFit())
        }
        let fps = assets.fps
        return AnyView(TimelineView(.periodic(from: .now, by: 1 / fps)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let index = Int(time * fps) % frames.count
            let image = Image(nsImage: frames[index]).resizable().interpolation(.high).scaledToFit()
            switch motion {
            case .none:
                image
            case .talk:
                image.offset(y: CGFloat(sin(time * 9) * 1.5))
            case .dance:
                image
                    .rotationEffect(.degrees(sin(time * 6) * 9), anchor: .bottom)
                    .offset(x: CGFloat(sin(time * 3) * 6), y: CGFloat(-abs(sin(time * 6)) * 8))
            }
        })
    }
}

/// A couple of happy hops.
private struct Jump<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .offset(y: up ? -10 : 0)
            .scaleEffect(up ? 1.04 : 1, anchor: .bottom)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.interpolatingSpring(stiffness: 220, damping: 9).repeatCount(5, autoreverses: true)) { up = true }
            }
    }
}

/// The mascot's own small, see-through window, which the learner can drag to any corner.
@MainActor
final class MascotController {
    private var panel: NSPanel?
    private let session: Session
    private let extras: ExtrasSettings
    private let narrator: Narrator
    private let state = DanceState()
    private var moveObserver: NSObjectProtocol?
    private var farewell: DispatchWorkItem?
    private static let placementKey = "mascotPosition"

    final class DanceState: ObservableObject { @Published var dancing = false }

    init(session: Session, extras: ExtrasSettings, narrator: Narrator) {
        self.session = session
        self.extras = extras
        self.narrator = narrator
    }

    private struct Root: View {
        @ObservedObject var state: DanceState
        let onTap: () -> Void
        var body: some View { MascotView(dancing: state.dancing, onTap: onTap) }
    }

    private func build(level: Int) -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: level)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.canHide = false
        panel.hidesOnDeactivate = false
        let root = Root(state: state) { [weak self] in self?.tapped() }
            .environmentObject(session).environmentObject(extras).environmentObject(narrator)
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { _ in
            MainActor.assumeIsolated { WindowPlacement.save(panel, key: MascotController.placementKey) }
        }
        return panel
    }

    /// Clicking the mascot stops it talking, or has it read the current step again.
    private func tapped() {
        if narrator.isSpeaking { narrator.stop() } else if let text = session.spokenStep { narrator.speak(text) }
    }

    /// Shows the mascot (when enabled and its artwork is present), sized and placed as the learner left it.
    func show(on screen: NSScreen?, level: Int) {
        farewell?.cancel()
        state.dancing = false
        guard extras.showsMascot, MascotAssets.shared.isAvailable else { return hide(immediately: true) }
        let panel = self.panel ?? build(level: level)
        self.panel = panel
        resize(on: screen)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
    }

    /// Places and sizes the mascot. With `keepingCorner` it grows or shrinks where it stands (used while the
    /// size slider moves); otherwise it goes to its saved spot, or the default corner.
    func resize(on screen: NSScreen? = nil, keepingCorner: Bool = false) {
        guard let panel else { return }
        let side = CGFloat(extras.mascotSize)
        let size = NSSize(width: side, height: side)
        let visible = (screen ?? panel.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        var topLeft = WindowPlacement.saved(key: Self.placementKey, size: size)
            ?? NSPoint(x: visible.maxX - side - 28, y: visible.minY + side + 28)
        if keepingCorner, panel.isVisible, panel.frame.width > 0 {
            // Resizing in place: keep the bottom-right corner fixed.
            topLeft = NSPoint(x: panel.frame.maxX - side, y: panel.frame.minY + side)
        }
        panel.setFrame(NSRect(x: topLeft.x, y: topLeft.y - side, width: side, height: side), display: true)
    }

    /// Hides the mascot. After a finished session it dances for a few seconds first.
    func hide(immediately: Bool) {
        farewell?.cancel()
        guard let panel, panel.isVisible else { return }
        guard !immediately, extras.showsMascot else {
            state.dancing = false
            panel.orderOut(nil)
            return
        }
        state.dancing = true
        let work = DispatchWorkItem { [weak self] in
            guard let self, let panel = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; panel.animator().alphaValue = 0 }, completionHandler: {
                MainActor.assumeIsolated {
                    panel.orderOut(nil)
                    self.state.dancing = false
                }
            })
        }
        farewell = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    func resetPosition() {
        WindowPlacement.forget(key: Self.placementKey)
        resize(on: NSScreen.main)
    }
}
