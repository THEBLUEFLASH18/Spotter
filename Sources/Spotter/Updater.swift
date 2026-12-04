import AppKit
import Combine
import Sparkle

/// In-app updates through Sparkle. The feed URL and public key live in Info.plist
/// (written by scripts/bundle.sh); downloads come from the GitHub releases page.
@MainActor
final class Updater: NSObject, ObservableObject {
    @Published private(set) var canCheck = false
    @Published var automatic = true {
        didSet {
            guard controller.updater.automaticallyChecksForUpdates != automatic else { return }
            controller.updater.automaticallyChecksForUpdates = automatic
        }
    }

    private var controller: SPUStandardUpdaterController!

    /// Updates only work from a built Spotter.app that carries a feed URL and key,
    /// not from a bare `swift run` binary.
    static var isAvailable: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        return Bundle.main.bundleURL.pathExtension == "app"
            && info["SUFeedURL"] is String
            && (info["SUPublicEDKey"] as? String)?.isEmpty == false
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        automatic = controller.updater.automaticallyChecksForUpdates
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .assign(to: &$canCheck)
    }

    func checkForUpdates() {
        // Spotter has no Dock icon, so bring it forward or the dialog opens behind other apps.
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }
}

extension Updater: SPUUpdaterDelegate {
    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        NSLog("Spotter update: found version %@", item.displayVersionString)
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        NSLog("Spotter update: none available (%@)", error.localizedDescription)
    }

    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        NSLog("Spotter update: stopped (%@)", error.localizedDescription)
    }
}

extension Updater: SPUStandardUserDriverDelegate {
    /// Menu bar apps must opt in. Scheduled finds then open quietly behind other apps
    /// instead of jumping in front of what the user is typing.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        // Only come forward when the user asked for the check.
        guard state.userInitiated else { return }
        DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
    }
}
