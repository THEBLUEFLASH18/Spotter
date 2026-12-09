import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

/// Borderless panel that can still take typing.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// System-wide shortcut via Carbon, which needs no accessibility permission.
final class HotKeys {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var handler: EventHandlerRef?
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private static let signature = OSType(0x5350_5452) // "SPTR"

    /// Registers one shortcut. Each needs a distinct `id`.
    func add(id: UInt32, keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        HotKeys.installHandlerOnce()
        guard refs[id] == nil else { return }
        HotKeys.actions[id] = action
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: HotKeys.signature, id: id)
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs[id] = ref
        } else {
            HotKeys.actions[id] = nil
            NSLog("Spotter: could not register global shortcut %d (%d)", id, status)
        }
    }

    /// Gives the key combination back to other apps.
    func remove(id: UInt32) {
        guard let ref = refs.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(ref)
        HotKeys.actions[id] = nil
    }

    private static func installHandlerOnce() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr, hotKeyID.signature == HotKeys.signature else { return OSStatus(eventNotHandledErr) }
            let id = hotKeyID.id
            DispatchQueue.main.async { HotKeys.actions[id]?() }
            return noErr
        }, 1, &spec, nil, &handler)
    }
}

/// Owns the two overlay windows: the click-through edge glow and the coach bar.
@MainActor
final class OverlayController: NSObject, NSApplicationDelegate {
    /// `Spotter --demo-pointer` shows the arrow at a fixed spot, to check how it looks without an AI call.
    let session = Session(
        pointer: CommandLine.arguments.contains("--demo-pointer")
            ? Planner.Target(rect: CGRect(x: 0.012, y: 0.2, width: 0.03, height: 0.05), label: "Run and Debug")
            : nil,
        // The real session is saved as it goes, so it can be picked up after a quit or a crash.
        storeURL: SessionStore.defaultURL)
    private var edge: NSWindow!
    private var panel: KeyPanel!
    private var statusItem: NSStatusItem!
    private let hotKeys = HotKeys()
    /// The display the overlay is on, which is also the one screenshots are taken of.
    private var overlayScreen: NSScreen?
    private var phaseWatch: AnyCancellable?
    private var screenWatch: AnyCancellable?
    private var repoint: DispatchWorkItem?
    private var keyMonitor: Any?
    private var visible = false
    private var settingsWindow: NSWindow?
    private var updater: Updater?
    private let ai = AISettings()
    private let editors = EditorSettings()
    private let practice = PracticeSettings()
    private let extras = ExtrasSettings()
    private let narrator = Narrator()
    private lazy var mascot = MascotController(session: session, extras: extras, narrator: narrator)
    private lazy var videos = VideoPlayerController(extras: extras)
    private var watches: [AnyCancellable] = []
    private var placing = false
    private static let barPlacementKey = "barPosition"

    /// Transparent margin around the bar so its glow isn't clipped by the window.
    private let glowMargin: CGFloat = 90
    /// Wide enough for the bar at its widest plus its glow; the empty parts are see-through and click-through.
    private let panelSize = NSSize(width: CGFloat(ExtrasSettings.barWidths.upperBound) + 220, height: 600)

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Updater.isAvailable { updater = Updater() }
        session.ai = ai
        session.editors = editors
        session.practice = practice
        // The overlay floats above everything, including the folder picker, so it steps down while one is open.
        practice.willChoose = { [weak self] in
            self?.panel.level = .normal
            self?.edge.level = .normal
        }
        practice.didChoose = { [weak self] in
            guard let self else { return }
            let base = Int(CGWindowLevelForKey(.statusWindow))
            self.edge.level = NSWindow.Level(rawValue: base + 1)
            self.panel.level = NSWindow.Level(rawValue: base + 2)
            if self.visible {
                self.edge.orderFrontRegardless()
                self.panel.makeKeyAndOrderFront(nil)
            }
        }
        NSApp.mainMenu = makeMainMenu()
        buildWindows()
        buildStatusItem()
        session.onDismiss = { [weak self] completed in self?.hide(completed: completed) }
        session.extras = extras
        session.playVideo = { [weak self] id, start, title in
            guard let self else { return }
            self.videos.play(id: id, start: start, title: title, level: Int(CGWindowLevelForKey(.statusWindow)) + 2)
        }
        videos.onFallback = { [weak self] message in self?.session.noteVideo(message) }
        narrator.extras = extras
        narrator.prepareIfDownloaded()
        watchForNarration()

        // Control-Option-S toggles the overlay from anywhere. (Control-Option-Space is taken
        // by macOS for switching keyboard input sources.)
        let modifiers = controlKey | optionKey
        hotKeys.add(id: 1, keyCode: kVK_ANSI_S, modifiers: modifiers) { [weak self] in self?.toggle() }
        // Next, Back and Look again are only claimed while a step is showing (see syncStepShortcuts).
        phaseWatch = session.$phase.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.syncStepShortcuts() }
        // Switching screen access off takes effect at once, even for a look already under way.
        screenWatch = ai.$seesScreen.receive(on: DispatchQueue.main).sink { [weak self] on in
            if !on { self?.session.stopPointing() }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // The glow and highlights follow the app in front: see syncEdge.
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(frontChanged), name: name, object: nil)
        }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(frontChanged), name: name, object: panel)
        }
        watches.append(extras.$glowOnlyOverEditor.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.syncEdge() })
        watches.append(editors.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.syncEdge() })
        session.mayLook = { [weak self] in self?.edgeBelongs ?? true }
        session.capture = { [weak self] limits in
            // The one gate every screenshot passes through: nothing is captured unless the setting is on now.
            guard let self, self.ai.seesScreen else {
                throw Planner.Failure(message: "Screen access is switched off in Spotter’s settings.")
            }
            // Use the display the overlay is on, if it is still connected.
            let remembered = self.overlayScreen.flatMap { old in NSScreen.screens.first { $0 == old } }
            guard let screen = remembered ?? NSScreen.main else {
                throw Planner.Failure(message: "Spotter couldn’t work out which display to look at.")
            }
            return try await ScreenCapture.capture(screen, limits: limits)
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handleKey(event) ? nil : event
        }
        show()
        // `Spotter --demo-finish` ends a session a few seconds after launch, to check the mascot's victory clip
        // and the fade that follows it.
        if CommandLine.arguments.contains("--demo-finish") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.hide(completed: true) }
        }
        // `Spotter --settings` opens Settings straight away (handy when working on that window).
        if CommandLine.arguments.contains("--settings") { openSettings() }
        // `Spotter --demo-video <id>` opens the floating video window, muted, to check that playback works.
        if let flag = CommandLine.arguments.firstIndex(of: "--demo-video"), flag + 1 < CommandLine.arguments.count {
            extras.videoDestination = .spotter
            videos.onFallback = { message in NSLog("Spotter video: %@", message) }
            videos.play(id: CommandLine.arguments[flag + 1], start: 60, title: "Demo video",
                        level: Int(CGWindowLevelForKey(.statusWindow)) + 2, muted: true)
        }
    }

    // MARK: Windows

    private func buildWindows() {
        let base = Int(CGWindowLevelForKey(.statusWindow))

        edge = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        configure(edge, level: base + 1)
        edge.ignoresMouseEvents = true
        edge.contentView = NSHostingView(rootView: ZStack {
            EdgeGlowView()
            PointerView()
        }.environmentObject(session).environmentObject(extras))

        panel = KeyPanel(contentRect: NSRect(origin: .zero, size: panelSize),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        configure(panel, level: base + 2)
        let root = VStack(spacing: 0) {
            CoachBar().padding(.top, glowMargin)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environmentObject(session)
        .environmentObject(editors)
        .environmentObject(practice)
        .environmentObject(extras)
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host
        // Remember where the learner drags the bar.
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.visible, !self.placing else { return }
                WindowPlacement.save(self.panel, key: OverlayController.barPlacementKey)
            }
        }
    }

    /// The mascot reads each step, and what the check said, when reading aloud is on.
    private func watchForNarration() {
        session.$phase.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] phase in
            guard let self else { return }
            if case .step = phase, self.visible, self.extras.readsAloud, self.extras.showsMascot, let text = self.session.spokenStep {
                self.narrator.speak(text)
            } else {
                self.narrator.stop()
            }
        }.store(in: &watches)
        session.$review.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] review in
            guard let self, self.visible, self.extras.readsAloud, self.extras.showsMascot else { return }
            switch review {
            case .needsWork(let message), .passed(let message), .unchecked(let message): self.narrator.speak(message)
            // Starting a check doesn't cut the mascot off mid-sentence; only new text replaces old.
            case .checking, .none: break
            }
        }.store(in: &watches)
        extras.$readsAloud.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] on in
            if !on { self?.narrator.stop() }
        }.store(in: &watches)
        extras.$showsMascot.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshMascot() }.store(in: &watches)
        extras.$mascotSize.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.mascot.resize(keepingCorner: true) }.store(in: &watches)
    }

    private func refreshMascot() {
        guard visible else { return }
        if extras.showsMascot {
            mascot.show(on: overlayScreen, level: Int(CGWindowLevelForKey(.statusWindow)) + 2)
        } else {
            narrator.stop()
            mascot.hide(immediately: true)
        }
    }

    /// Puts the bar, the mascot and the video window back where they start.
    @objc func resetPositions() {
        WindowPlacement.forget(key: OverlayController.barPlacementKey)
        extras.barWidth = nil
        mascot.resetPosition()
        if visible { layout() }
    }

    private func configure(_ window: NSWindow, level: Int) {
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = NSWindow.Level(rawValue: level)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        // Cmd-H must not take the overlay away behind the toggle's back.
        window.canHide = false
        window.alphaValue = 0
    }

    private func layout() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        overlayScreen = screen
        let frame = screen.frame
        edge.setFrame(frame, display: true)

        // The bar sits 12pt under the menu bar, centred beneath the notch.
        let menuBar = max(frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top, 24)
        let barTop = frame.maxY - menuBar - 6
        var origin = NSPoint(x: frame.midX - panelSize.width / 2,
                             y: barTop + glowMargin - panelSize.height)
        // If the learner has dragged the bar somewhere, it goes back there.
        let barWidth = CGFloat(extras.barWidth ?? SignalBar.defaultWidth)
        let bar = NSRect(x: (panelSize.width - barWidth) / 2, y: glowMargin, width: barWidth, height: 60)
        if let saved = WindowPlacement.saved(key: OverlayController.barPlacementKey, size: panelSize, core: bar) {
            origin = NSPoint(x: saved.x, y: saved.y - panelSize.height)
        }
        placing = true
        panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)
        placing = false
    }

    /// Control-Option-N / B / P are taken from other apps only while a step is on screen, so they keep
    /// working elsewhere (some editors use them) whenever Spotter is hidden or idle.
    private func syncStepShortcuts() {
        var showingStep = false
        if visible, case .step = session.phase { showingStep = true }
        let modifiers = controlKey | optionKey
        if showingStep {
            hotKeys.add(id: 2, keyCode: kVK_ANSI_N, modifiers: modifiers) { [weak self] in self?.session.next() }
            hotKeys.add(id: 3, keyCode: kVK_ANSI_B, modifiers: modifiers) { [weak self] in self?.session.back() }
            hotKeys.add(id: 4, keyCode: kVK_ANSI_P, modifiers: modifiers) { [weak self] in self?.session.point(force: true) }
        } else {
            for id in [2, 3, 4] as [UInt32] { hotKeys.remove(id: id) }
        }
    }

    /// A display was added, removed or resized: refit the overlay and take a fresh look once things settle.
    @objc private func screensChanged() {
        guard visible else { return }
        layout()
        session.stopPointing()
        repoint?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.visible, case .step = self.session.phase else { return }
            self.session.point()
        }
        repoint = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    // MARK: Show / hide

    func toggle() { visible ? hide() : show() }

    /// Whether the glow and highlights should be on screen: Spotter is showing, and (unless the learner
    /// switched that off) they are in Spotter or in an editor.
    private var edgeBelongs: Bool {
        let front = NSWorkspace.shared.frontmostApplication
        return visible && Editor.overlayBelongs(
            onlyOverEditor: extras.glowOnlyOverEditor,
            editorKnown: editors.currentID != nil,
            frontBundleID: front?.bundleIdentifier,
            spotterIsFront: NSApp.isActive || front?.processIdentifier == ProcessInfo.processInfo.processIdentifier,
            barHasFocus: panel.isKeyWindow)
    }

    @objc private func frontChanged() { syncEdge() }

    /// Fades the glow and highlights in or out to match the app in front. The bar and mascot stay.
    private func syncEdge() {
        guard visible, edge != nil else { return }
        let belongs = edgeBelongs
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            edge.animator().alphaValue = belongs ? 1 : 0
        }
        // A step that arrived while another app was in front was not looked at; look now.
        // Wait a moment first: the editor is still coming forward when the notification arrives.
        if belongs, session.lookDeferred { session.point(after: 0.8, force: true) }
    }

    func show() {
        layout()
        visible = true
        edge.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        session.focusTick += 1
        mascot.show(on: overlayScreen, level: Int(CGWindowLevelForKey(.statusWindow)) + 2)
        syncStepShortcuts()
        // Coming back mid-session: the screen has probably changed, so look again rather than trust an old arrow.
        if case .step = session.phase, !CommandLine.arguments.contains("--demo-pointer") { session.point() }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            edge.animator().alphaValue = edgeBelongs ? 1 : 0
            panel.animator().alphaValue = 1
        }
    }

    func hide(completed: Bool = false) {
        guard visible else { return }
        visible = false
        narrator.stop()
        // After a finished session the mascot dances for a moment before it goes.
        mascot.hide(immediately: !completed)
        syncStepShortcuts()
        // Never leave an arrow behind for the next time the overlay appears.
        session.stopPointing()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            edge.animator().alphaValue = 0
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.visible else { return }
                self.edge.orderOut(nil)
                self.panel.orderOut(nil)
                // With nothing else of Spotter's on screen, step aside so typing goes back to the editor.
                let others = NSApp.windows.contains {
                    $0.isVisible && $0 !== self.edge && $0 !== self.panel && $0.styleMask.contains(.titled)
                }
                if NSApp.isActive, !others { NSApp.hide(nil) }
            }
        })
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        if session.phase == .idle, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let index = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3].firstIndex(of: Int(event.keyCode)) {
            session.mode = Mode.allCases[index]
            return true
        }
        switch Int(event.keyCode) {
        case kVK_Escape:
            session.escape()
            return true
        case kVK_LeftArrow:
            guard case .step = session.phase else { return false }
            session.back()
            return true
        case kVK_Return where session.phase == .starter:
            session.createStarter()
            return true
        case kVK_RightArrow, kVK_Return:
            if session.isFailed, Int(event.keyCode) == kVK_Return {
                session.start() // retry
                return true
            }
            guard case .step = session.phase else { return false }
            session.next()
            return true
        default:
            return false
        }
    }

    // MARK: Menu bar

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "circle.circle", accessibilityDescription: "Spotter")

        let menu = NSMenu()
        let toggleItem = NSMenuItem(title: "Show or Hide Spotter", action: #selector(toggleFromMenu), keyEquivalent: "s")
        toggleItem.keyEquivalentModifierMask = [.control, .option]
        toggleItem.target = self
        menu.addItem(toggleItem)
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let resetItem = NSMenuItem(title: "Reset Window Positions", action: #selector(resetPositions), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)
        if updater != nil {
            let updateItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
            updateItem.target = self
            menu.addItem(updateItem)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Spotter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    @objc private func toggleFromMenu() { toggle() }

    /// Clicking the Dock icon brings the overlay back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !visible { show() }
        return true
    }

    /// Closing Settings (the only ordinary window) must not quit a menu bar coach.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// The menu bar shown while Spotter is the active app. Its Edit items are also what make
    /// Cmd-V, Cmd-C and Cmd-A work in text fields.
    private func makeMainMenu() -> NSMenu {
        func item(_ title: String, _ action: Selector?, _ key: String = "", target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = target
            return item
        }
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(item("About Spotter", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Settings…", #selector(openSettings), ",", target: self))
        appMenu.addItem(item("Reset Window Positions", #selector(resetPositions), target: self))
        if updater != nil {
            appMenu.addItem(item("Check for Updates…", #selector(checkForUpdates), target: self))
        }
        appMenu.addItem(.separator())
        let toggleItem = item("Show or Hide Spotter", #selector(toggleFromMenu), "s", target: self)
        toggleItem.keyEquivalentModifierMask = [.control, .option]
        appMenu.addItem(toggleItem)
        appMenu.addItem(.separator())
        appMenu.addItem(item("Hide Spotter", #selector(NSApplication.hide(_:)), "h"))
        appMenu.addItem(item("Quit Spotter", #selector(NSApplication.terminate(_:)), "q"))
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(item("Undo", Selector(("undo:")), "z"))
        let redo = item("Redo", Selector(("redo:")), "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        editMenu.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        editMenu.addItem(item("Paste", #selector(NSText.paste(_:)), "v"))
        editMenu.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))
        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w"))
        windowMenu.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        return main
    }

    @objc private func checkForUpdates() { updater?.checkForUpdates() }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: .zero,
                                  styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Spotter Settings"
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(Theme.ink)
            window.isReleasedWhenClosed = false
            let content = SettingsView(updater: updater)
                .environmentObject(session).environmentObject(ai).environmentObject(editors).environmentObject(practice).environmentObject(extras).environmentObject(narrator)
            // Settings is taller than a small laptop screen, so it scrolls inside a window that fits.
            let ideal = NSHostingView(rootView: content).fittingSize
            let room = (NSScreen.main?.visibleFrame.height ?? 800) - 60
            let size = NSSize(width: max(ideal.width, 660), height: min(ideal.height + 24, room))
            let host = NSHostingView(rootView: ScrollView(.vertical) { content }
                .frame(width: size.width, height: size.height)
                .background(Theme.ink))
            host.sizingOptions = []
            window.contentView = host
            window.setContentSize(size)
            window.center()
            // Keep the title bar clear of the coach bar at the top of the screen.
            // On a small screen the clearance gives way, so the bottom never slips under the Dock.
            if let screen = window.screen ?? NSScreen.main {
                let visible = screen.visibleFrame
                let top = min(visible.maxY, max(visible.maxY - 110, visible.minY + window.frame.height))
                if window.frame.maxY > top {
                    window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
                }
            }
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        // macOS may decline to activate a menu bar app; still bring the window to the front.
        settingsWindow?.orderFrontRegardless()
    }

}
