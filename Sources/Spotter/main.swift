import AppKit

MainActor.assumeIsolated {
    let arguments = CommandLine.arguments
    if let flag = arguments.firstIndex(of: "--snapshot"), flag + 1 < arguments.count {
        exit(Snapshot.write(to: arguments[flag + 1]) ? 0 : 1)
    }

    let app = NSApplication.shared
    let controller = OverlayController()
    app.delegate = controller
    app.setActivationPolicy(.accessory) // menu bar only, no Dock icon
    app.run()
}
