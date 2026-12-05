import AppKit
#if arch(arm64)
import FluidAudio
#endif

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

    // `Spotter --voice-test out.wav` gets the natural voice ready (downloading it if needed), renders two
    // sentences to a file without playing anything, and prints how long each part took.
    if let flag = arguments.firstIndex(of: "--voice-test"), flag + 1 < arguments.count {
        let path = arguments[flag + 1]
        #if arch(arm64)
        if #available(macOS 15, *) {
            Task {
                do {
                    let manager = PocketTtsSmallManager(model: .phonon31m)
                    let started = Date()
                    try FileManager.default.createDirectory(at: Narrator.voicesFolder, withIntermediateDirectories: true)
                    try await manager.initialize(directory: Narrator.voicesFolder) { _ in }
                    print(String(format: "model ready in %.1f s", Date().timeIntervalSince(started)))
                    print("voices:", ((try? await manager.availableVoices()) ?? []).sorted().joined(separator: ", "))
                    for (index, sentence) in SpeechText.sentences(
                        "Create an empty Set with `new Set()`. A Set keeps each value only once, so adding the same thing twice changes nothing."
                    ).enumerated() {
                        let t = Date()
                        let wav = try await manager.synthesize(text: sentence)
                        print(String(format: "sentence %d: %d bytes of audio in %.2f s", index + 1, wav.count, Date().timeIntervalSince(t)))
                        if index == 0 { try wav.write(to: URL(fileURLWithPath: path)) }
                    }
                    exit(0)
                } catch {
                    print("voice test failed: \(error)")
                    exit(1)
                }
            }
            RunLoop.main.run()
        }
        #endif
        print("The natural voice is not available on this Mac.")
        exit(1)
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
