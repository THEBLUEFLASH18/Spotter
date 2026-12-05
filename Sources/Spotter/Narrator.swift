import AVFoundation
import SwiftUI
#if arch(arm64)
import FluidAudio
#endif

/// Where the optional natural voice stands.
enum NaturalVoiceState: Equatable {
    /// This Mac can't run it (Intel, or macOS older than 15); the message says which.
    case unavailable(String)
    case notDownloaded
    case downloading(Double)
    /// Downloaded; the Mac is getting the model ready (slow the first time only).
    case preparing
    case ready
    case failed(String)
}

/// Reads the bar's text aloud for the mascot.
///
/// Two voices: the Mac's own (works everywhere, no setup) and an optional on-device neural voice,
/// Gradium's Phonon run through FluidAudio, downloaded once on request. Both speak sentence by sentence.
@MainActor
final class Narrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    @Published private(set) var isSpeaking = false
    @Published private(set) var natural: NaturalVoiceState = .notDownloaded
    /// The natural voices found in the downloaded model.
    @Published private(set) var naturalVoices: [String] = []
    /// The name of the Mac voice in use, for Settings.
    @Published private(set) var systemVoiceName = ""

    /// Preferences (which voice, speed). Set once at launch.
    var extras: ExtrasSettings?

    private let synthesizer = AVSpeechSynthesizer()
    private var systemVoice: AVSpeechSynthesisVoice?
    /// Bumped by every speak() and stop(): anything belonging to an older number is ignored.
    private var generation = 0
    private var remainingUtterances = 0
    private var player: AVAudioPlayer?
    private var playback: CheckedContinuation<Void, Never>?
    private var speaking: Task<Void, Never>?
    /// The loaded neural model (a `PocketTtsSmallManager`), kept untyped because it needs macOS 15.
    private var engine: Any?
    private var neuralFailures = 0

    private static let downloadedKey = "naturalVoiceDownloaded"
    static let naturalVoiceSize = "about 175 MB"
    /// The voice used until the learner picks another.
    static let defaultNaturalVoice = "en_us_Zoey"

    override init() {
        super.init()
        synthesizer.delegate = self
        refreshSystemVoice()
        NotificationCenter.default.addObserver(
            forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshSystemVoice() }
        }
        natural = Self.eligibility ?? .notDownloaded
    }

    // MARK: Speaking

    /// Reads text aloud, replacing whatever was being read.
    func speak(_ text: String) {
        let sentences = SpeechText.sentences(text)
        halt()
        guard !sentences.isEmpty else { return }
        generation += 1
        let mine = generation
        isSpeaking = true
        if extras?.voiceKind == "natural", natural == .ready, engine != nil, neuralFailures < 2 {
            speaking = Task { [weak self] in await self?.speakNaturally(sentences, generation: mine) }
        } else {
            speakWithSystemVoice(sentences)
        }
    }

    func stop() {
        halt()
        isSpeaking = false
    }

    /// Silences everything and invalidates anything in flight.
    private func halt() {
        generation += 1
        speaking?.cancel()
        speaking = nil
        remainingUtterances = 0
        // Finish the current word rather than chopping it in half.
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .word) }
        player?.stop()
        player = nil
        playback?.resume()
        playback = nil
    }

    private func finished(generation ended: Int) {
        guard ended == generation else { return }
        isSpeaking = false
    }

    // MARK: The Mac's own voice

    /// The best voice installed, by name: premium first, then enhanced, then the plain default.
    /// Novelty voices and the very small "super-compact" ones are never chosen.
    private func refreshSystemVoice() {
        let preferred = Locale.preferredLanguages.first ?? "en-US"
        let british = preferred.hasPrefix("en-GB") || preferred.hasPrefix("en-AU") || preferred.hasPrefix("en-IE")
        let names = british
            ? ["Serena", "Malcolm", "Kate", "Daniel", "Zoe", "Ava", "Samantha"]
            : ["Zoe", "Ava", "Evan", "Nathan", "Noelle", "Joelle", "Allison", "Tom", "Susan", "Samantha"]
        let english = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en")
                && !$0.identifier.contains("super-compact")
                && !$0.identifier.contains("eloquence")
                && !$0.identifier.contains("speech.synthesis") // the novelty voices
                && !$0.identifier.contains("siri") // not usable by other apps
        }
        func rank(_ voice: AVSpeechSynthesisVoice) -> Int {
            let order = names.firstIndex { voice.name.hasPrefix($0) } ?? names.count
            return voice.quality.rawValue * 1000 - order * 10 + (voice.language == preferred ? 1 : 0)
        }
        systemVoice = english.max { rank($0) < rank($1) } ?? AVSpeechSynthesisVoice(language: "en-US")
        let quality: String
        switch systemVoice?.quality {
        case .premium: quality = " (Premium)"
        case .enhanced: quality = " (Enhanced)"
        default: quality = ""
        }
        systemVoiceName = (systemVoice?.name ?? "the default voice") + quality
    }

    /// True when the Mac has nothing better than its basic voice.
    var systemVoiceIsBasic: Bool { (systemVoice?.quality ?? .default) == .default }

    private func speakWithSystemVoice(_ sentences: [String]) {
        let speed = extras?.speechSpeed ?? 1
        remainingUtterances = sentences.count
        for sentence in sentences {
            let utterance = AVSpeechUtterance(string: sentence)
            utterance.voice = systemVoice
            // A touch slower than the default, which rushes; the basic voice needs it most.
            let base: Float = systemVoiceIsBasic ? 0.47 : 0.49
            utterance.rate = min(max(base * Float(speed), AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
            utterance.postUtteranceDelay = 0.22
            synthesizer.speak(utterance)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.remainingUtterances > 0 else { return }
            self.remainingUtterances -= 1
            if self.remainingUtterances == 0, self.speaking == nil { self.isSpeaking = false }
        }
    }

    // MARK: The natural voice

    /// Why this Mac can't run the natural voice, or nil when it can.
    private static var eligibility: NaturalVoiceState? {
        #if arch(arm64)
        if #available(macOS 15, *) { return nil }
        return .unavailable("The natural voice needs macOS 15 or later.")
        #else
        return .unavailable("The natural voice needs a Mac with Apple silicon.")
        #endif
    }

    static var voicesFolder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("Spotter/Voices", isDirectory: true)
    }

    /// Where the library keeps the Phonon model inside the voices folder.
    static var modelFolder: URL {
        voicesFolder.appendingPathComponent("Models/pocket-tts/phonon/phonon-31m-en", isDirectory: true)
    }

    /// At launch: if the voice was downloaded before, get it ready quietly.
    func prepareIfDownloaded() {
        guard Self.eligibility == nil, UserDefaults.standard.bool(forKey: Self.downloadedKey) else { return }
        loadNaturalVoice(downloading: false)
    }

    /// Downloads the voice model (once) and gets it ready. Called from the button in Settings.
    func downloadNaturalVoice() {
        guard Self.eligibility == nil else { return }
        loadNaturalVoice(downloading: true)
    }

    private func loadNaturalVoice(downloading: Bool) {
        switch natural {
        case .downloading, .preparing: return
        default: break
        }
        natural = downloading ? .downloading(0) : .preparing
        #if arch(arm64)
        guard #available(macOS 15, *) else { return }
        Task { [weak self] in
            do {
                let folder = Narrator.voicesFolder
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let manager = PocketTtsSmallManager(model: .phonon31m)
                let pack = Narrator.modelFolder
                if downloading {
                    // If an earlier download was cut short, drop the file the library treats as "all here",
                    // so it checks every file again and resumes the missing ones instead of failing forever.
                    if !UserDefaults.standard.bool(forKey: Narrator.downloadedKey) {
                        try? FileManager.default.removeItem(at: pack.appendingPathComponent("arch.json"))
                    }
                    try await manager.initialize(directory: folder) { progress in
                        Task { @MainActor in
                            guard let self, case .downloading = self.natural else { return }
                            self.natural = progress.fractionCompleted >= 0.999 ? .preparing : .downloading(progress.fractionCompleted)
                        }
                    }
                } else {
                    // At launch: load what is on disk and never reach for the network. If the model has
                    // gone missing, say so and let the learner decide whether to download it again.
                    guard FileManager.default.fileExists(atPath: pack.appendingPathComponent("arch.json").path) else {
                        UserDefaults.standard.set(false, forKey: Narrator.downloadedKey)
                        self?.natural = .notDownloaded
                        if self?.extras?.voiceKind == "natural" { self?.extras?.voiceKind = "system" }
                        return
                    }
                    try await manager.load(from: pack)
                }
                // The model ships voices in several languages and some storybook characters; Spotter speaks English.
                let voices = ((try? await manager.availableVoices()) ?? []).filter { $0.hasPrefix("en_") }.sorted()
                // A short silent run so the first real sentence doesn't wait on the model warming up.
                _ = try? await manager.synthesize(text: "Ready.")
                guard let self else { return }
                self.engine = manager
                self.naturalVoices = voices
                self.neuralFailures = 0
                self.natural = .ready
                NSLog("Spotter voice: natural voice ready with %d English voices", voices.count)
                UserDefaults.standard.set(true, forKey: Narrator.downloadedKey)
                if downloading { self.extras?.voiceKind = "natural" }
            } catch {
                NSLog("Spotter voice: natural voice failed: %@", String(describing: error))
                self?.natural = .failed("The natural voice couldn’t be set up: \(error.localizedDescription)")
            }
        }
        #endif
    }

    /// Removes the downloaded voice and goes back to the Mac's own.
    func deleteNaturalVoice() {
        stop()
        engine = nil
        naturalVoices = []
        try? FileManager.default.removeItem(at: Self.voicesFolder)
        UserDefaults.standard.set(false, forKey: Self.downloadedKey)
        extras?.voiceKind = "system"
        natural = Self.eligibility ?? .notDownloaded
    }

    /// Renders one sentence at a time, preparing the next while the current one plays.
    /// Any trouble hands the rest to the Mac's own voice, so the learner is never left in silence.
    private func speakNaturally(_ sentences: [String], generation mine: Int) async {
        #if arch(arm64)
        guard #available(macOS 15, *), let manager = engine as? PocketTtsSmallManager else {
            if mine == generation { speakWithSystemVoice(sentences) }
            return
        }
        let chosen = extras?.naturalVoice ?? ""
        let voice: String? = naturalVoices.contains(chosen) ? chosen
            : (naturalVoices.contains(Narrator.defaultNaturalVoice) ? Narrator.defaultNaturalVoice : nil)
        func render(_ index: Int) -> Task<Data, Error> {
            let text = sentences[index]
            return Task { try await manager.synthesize(text: text, voice: voice) }
        }
        var next: Task<Data, Error>? = render(0)
        for index in sentences.indices {
            guard mine == generation, let current = next else { return }
            next = index + 1 < sentences.count ? render(index + 1) : nil
            do {
                let audio = try await current.value
                guard mine == generation else { next?.cancel(); return }
                try await play(audio)
                // A breath between sentences.
                if next != nil { try? await Task.sleep(for: .milliseconds(140)) }
            } catch {
                next?.cancel()
                guard mine == generation else { return }
                neuralFailures += 1
                if neuralFailures >= 2 {
                    natural = .failed("The natural voice ran into trouble, so Spotter went back to your Mac’s voice. Download it again to retry.")
                }
                speaking = nil
                speakWithSystemVoice(Array(sentences[index...]))
                return
            }
        }
        if mine == generation {
            speaking = nil
            isSpeaking = false
        }
        #else
        if mine == generation { speakWithSystemVoice(sentences) }
        #endif
    }

    private func play(_ wav: Data) async throws {
        let player = try AVAudioPlayer(data: wav)
        player.delegate = self
        player.enableRate = true
        player.rate = Float(min(max(extras?.speechSpeed ?? 1, 0.75), 1.4))
        self.player = player
        guard player.play() else { throw NSError(domain: "Spotter.Narrator", code: 1) }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            playback = continuation
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.player === player else { return }
            self.player = nil
            self.playback?.resume()
            self.playback = nil
        }
    }
}
