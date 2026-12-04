import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Borderless panel that can still take typing.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// System-wide shortcut via Carbon, which needs no accessibility permission.
final class HotKey {
    private static var action: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        HotKey.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &spec, nil, &handler)
        let id = EventHotKeyID(signature: OSType(0x5350_5452), id: 1) // "SPTR"
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref)
        if status != noErr { NSLog("Spotter: could not register the global shortcut (%d)", status) }
    }
}

/// Owns the two overlay windows: the click-through edge glow and the coach bar.
@MainActor
final class OverlayController: NSObject, NSApplicationDelegate {
    let session = Session()
    private var edge: NSWindow!
    private var panel: KeyPanel!
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var keyMonitor: Any?
    private var visible = false
    private var settingsWindow: NSWindow?
    private var updater: Updater?

    /// Transparent margin around the bar so its glow isn't clipped by the window.
    private let glowMargin: CGFloat = 90
    private let panelSize = NSSize(width: 900, height: 440)

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Updater.isAvailable { updater = Updater() }
        buildWindows()
        buildStatusItem()
        session.onDismiss = { [weak self] in self?.hide() }

        // Control-Option-S toggles the overlay from anywhere. (Control-Option-Space is taken
        // by macOS for switching keyboard input sources.)
        hotKey = HotKey(keyCode: kVK_ANSI_S, modifiers: controlKey | optionKey) { [weak self] in
            self?.toggle()
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handleKey(event) ? nil : event
        }
        show()
    }

    // MARK: Windows

    private func buildWindows() {
        let base = Int(CGWindowLevelForKey(.statusWindow))

        edge = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        configure(edge, level: base + 1)
        edge.ignoresMouseEvents = true
        edge.contentView = NSHostingView(rootView: EdgeGlowView().environmentObject(session))

        panel = KeyPanel(contentRect: NSRect(origin: .zero, size: panelSize),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        configure(panel, level: base + 2)
        let root = VStack(spacing: 0) {
            CoachBar().padding(.top, glowMargin)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environmentObject(session)
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host
    }

    private func configure(_ window: NSWindow, level: Int) {
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = NSWindow.Level(rawValue: level)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
    }

    private func layout() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = screen.frame
        edge.setFrame(frame, display: true)

        // The bar sits 12pt under the menu bar, centred beneath the notch.
        let menuBar = max(frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top, 24)
        let barTop = frame.maxY - menuBar - 12
        let origin = NSPoint(x: frame.midX - panelSize.width / 2,
                             y: barTop + glowMargin - panelSize.height)
        panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)
    }

    // MARK: Show / hide

    func toggle() { visible ? hide() : show() }

    func show() {
        layout()
        visible = true
        edge.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        session.focusTick += 1
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            edge.animator().alphaValue = 1
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        guard visible else { return }
        visible = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            edge.animator().alphaValue = 0
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.visible else { return }
                self.edge.orderOut(nil)
                self.panel.orderOut(nil)
            }
        })
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Escape:
            session.escape()
            return true
        case kVK_LeftArrow:
            guard case .step = session.phase else { return false }
            session.back()
            return true
        case kVK_RightArrow, kVK_Return:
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

    @objc private func checkForUpdates() { updater?.checkForUpdates() }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: .zero,
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Spotter Settings"
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(Theme.ink)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(updater: updater).environmentObject(session))
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

}
