import AppKit

MainActor.assumeIsolated {
    let arguments = CommandLine.arguments
    if let flag = arguments.firstIndex(of: "--snapshot"), flag + 1 < arguments.count {
        exit(Snapshot.write(to: arguments[flag + 1]) ? 0 : 1)
    }

    // `Spotter --capture-test out.jpg` saves one screenshot exactly as it would be sent to the AI.
    if let flag = arguments.firstIndex(of: "--capture-test"), flag + 1 < arguments.count {
        let path = arguments[flag + 1]
        _ = NSApplication.shared
        Task { @MainActor in
            do {
                guard let screen = NSScreen.main else { throw Planner.Failure(message: "No display found.") }
                let image = try await ScreenCapture.capture(screen, limits: (2576, 4784))
                try image.data.write(to: URL(fileURLWithPath: path))
                print("captured \(image.width)x\(image.height), \(image.data.count) bytes, screen \(Int(screen.frame.width))x\(Int(screen.frame.height)) points")
                exit(0)
            } catch {
                print("capture failed: \(Planner.describe(error))")
                exit(1)
            }
        }
        RunLoop.main.run()
    }

    // `Spotter --comment-tags` prints the comment tags found for VS Code on this Mac.
    if arguments.contains("--comment-tags") {
        print(CommentStyle.promptLine(CommentStyle.tags(editorID: "vscode")) ?? "No Better Comments extension found for VS Code.")
        exit(0)
    }

    let app = NSApplication.shared
    let controller = OverlayController()
    app.delegate = controller
    app.setActivationPolicy(.regular) // shows in the Dock, with its own menu bar
    app.run()
}
