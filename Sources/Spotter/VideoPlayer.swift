import AppKit
import WebKit

/// A web view that takes the very first click, so pausing or scrubbing never needs a second one
/// just because the video window wasn't the active window.
final class PlayerWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Spotter's own floating video window: always on top, movable and resizable, like picture-in-picture.
/// It plays YouTube's official embedded player and draws nothing over it.
@MainActor
final class VideoPlayerController: NSObject, WKScriptMessageHandler, NSWindowDelegate {
    private var panel: NSPanel?
    private var webView: WKWebView?
    private var current: (id: String, start: Int)?
    private let extras: ExtrasSettings
    /// Told when the embedded player can't play a video (owner disabled embedding, and so on).
    var onFallback: (String) -> Void = { _ in }

    /// The page's address identifies this app to YouTube; without one the player refuses with error 153.
    private static let identity = URL(string: "https://app.spotter.spotter")!

    init(extras: ExtrasSettings) {
        self.extras = extras
    }

    /// The player page. `id` must already be a validated YouTube id; nothing else is ever interpolated.
    static func page(id: String, start: Int, muted: Bool = false) -> String? {
        guard VideoFinder.isValidID(id) else { return nil }
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#player{position:absolute;inset:0;width:100%;height:100%}</style>
        </head><body><div id="player"></div><script>
        var tag = document.createElement('script');
        tag.src = 'https://www.youtube.com/iframe_api';
        document.head.appendChild(tag);
        function onYouTubeIframeAPIReady() {
          new YT.Player('player', {
            width: '100%', height: '100%', videoId: '\(id)',
            playerVars: { start: \(max(start, 0)), autoplay: 1, playsinline: 1, rel: 0, mute: \(muted ? 1 : 0), origin: '\(identity.absoluteString)' },
            events: { onError: function (e) { window.webkit.messageHandlers.spotter.postMessage(e.data); } }
          });
        }
        </script></body></html>
        """
    }

    private func build(level: Int) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 315),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .utilityWindow],
            backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: level)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.appearance = NSAppearance(named: .darkAqua)
        // YouTube's terms ask for a player of at least 480 by 270 at 16:9 with nothing drawn over it.
        panel.contentAspectRatio = NSSize(width: 16, height: 9)
        panel.contentMinSize = NSSize(width: 480, height: 270)
        panel.delegate = self

        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(self, name: "spotter")
        let web = PlayerWebView(frame: panel.contentLayoutRect, configuration: configuration)
        web.autoresizingMask = [.width, .height]
        panel.contentView = web
        webView = web

        // "Open in Brave" lives in the title bar, never on top of the video.
        let button = NSButton(title: Self.browserButtonTitle, target: self, action: #selector(openInBrowser))
        button.bezelStyle = .accessoryBarAction
        button.controlSize = .small
        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = button
        accessory.layoutAttribute = .trailing
        panel.addTitlebarAccessoryViewController(accessory)

        if !panel.setFrameUsingName("SpotterVideoWindow") {
            if let visible = NSScreen.main?.visibleFrame {
                panel.setFrameTopLeftPoint(NSPoint(x: visible.maxX - 590, y: visible.maxY - 90))
            }
        }
        panel.setFrameAutosaveName("SpotterVideoWindow")
        return panel
    }

    private static var browserButtonTitle: String {
        ExtrasSettings.braveURL != nil ? "Open in Brave" : "Open in Browser"
    }

    /// Plays a video from a given second, wherever the learner chose to watch.
    func play(id: String, start: Int, title: String, level: Int, muted: Bool = false) {
        guard VideoFinder.isValidID(id) else { return }
        current = (id, start)
        switch extras.videoDestination {
        case .brave:
            ExtrasSettings.open(VideoFinder.watchURL(id: id, start: start), preferBrave: true)
        case .browser:
            ExtrasSettings.open(VideoFinder.watchURL(id: id, start: start), preferBrave: false)
        case .spotter:
            guard let html = Self.page(id: id, start: start, muted: muted) else { return }
            let panel = self.panel ?? build(level: level)
            self.panel = panel
            panel.title = title.isEmpty ? "Video" : title
            webView?.loadHTMLString(html, baseURL: Self.identity)
            panel.orderFrontRegardless()
        }
    }

    @objc private func openInBrowser() {
        guard let current else { return }
        ExtrasSettings.open(VideoFinder.watchURL(id: current.id, start: current.start), preferBrave: true)
        close()
    }

    func close() {
        webView?.loadHTMLString("", baseURL: nil)
        panel?.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // Stop the sound when the window is closed.
        webView?.loadHTMLString("", baseURL: nil)
    }

    /// The embedded player reported an error (100/101/150: unavailable or not embeddable; 153: identity).
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "spotter", let current else { return }
        ExtrasSettings.open(VideoFinder.watchURL(id: current.id, start: current.start), preferBrave: true)
        close()
        onFallback("That video can’t play in Spotter’s window, so it was opened in your browser instead.")
    }
}
