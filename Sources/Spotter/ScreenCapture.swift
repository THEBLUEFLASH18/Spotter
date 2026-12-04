import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Takes one still picture of a display so the AI can see what the learner sees.
/// Needs the macOS Screen Recording permission, and only runs when the learner has switched it on.
enum ScreenCapture {
    /// Whether macOS currently lets Spotter capture the screen. Never prompts.
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the macOS permission alert the first time. A grant usually needs Spotter to be reopened.
    @discardableResult
    static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    static func openSystemSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }

    /// Captures `screen` without Spotter's own windows, sized so the model sees it without rescaling.
    @MainActor
    static func capture(_ screen: NSScreen, limits: (edge: Int, tokens: Int)) async throws -> Planner.Image {
        guard hasPermission else {
            throw Planner.Failure(message: "Spotter isn’t allowed to see the screen yet. Turn it on in System Settings, then reopen Spotter.")
        }
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            throw Planner.Failure(message: "Spotter couldn’t work out which display to look at.")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == number.uint32Value }) else {
            throw Planner.Failure(message: "Spotter couldn’t find that display.")
        }
        // Leave out Spotter itself, so the bar and the arrow never cover what the AI needs to see.
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        if #available(macOS 14.2, *) { filter.includeMenuBar = true }

        // Start from the screen's size in points (not Retina pixels) and shrink only if the model would.
        let points = screen.frame.size
        let size = Planner.fittedSize(
            width: Int(points.width.rounded()), height: Int(points.height.rounded()),
            maxEdge: limits.edge, maxTokens: limits.tokens)

        let config = SCStreamConfiguration()
        config.width = size.width
        config.height = size.height
        config.showsCursor = false
        config.captureResolution = .best

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let jpeg = jpegData(image) else {
            throw Planner.Failure(message: "Spotter couldn’t prepare the screenshot.")
        }
        return Planner.Image(data: jpeg, mediaType: "image/jpeg", width: image.width, height: image.height)
    }

    private static func jpegData(_ image: CGImage, quality: CGFloat = 0.85) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
