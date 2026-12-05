import AVFoundation
import SwiftUI

/// Reads the bar's text aloud for the mascot, using the Mac's built-in voices.
@MainActor
final class Narrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isSpeaking = false
    private let synthesizer = AVSpeechSynthesizer()
    /// What is being spoken now. An older utterance's late "finished" must not switch the state off.
    private var current: AVSpeechUtterance?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// The best English voice installed: premium, then enhanced, then whatever there is.
    private static let voice: AVSpeechSynthesisVoice? = {
        let preferred = Locale.preferredLanguages.first ?? "en-US"
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        func rank(_ voice: AVSpeechSynthesisVoice) -> Int {
            var score = voice.quality.rawValue * 10
            if voice.language == preferred { score += 2 }
            if voice.language == "en-US" { score += 1 }
            return score
        }
        return english.max { rank($0) < rank($1) } ?? AVSpeechSynthesisVoice(language: "en-US")
    }()

    /// Text as it should be spoken: no code ticks, and symbols a voice would stumble over removed.
    static func spoken(_ text: String) -> String {
        text.replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "✓", with: "")
            .replacingOccurrences(of: "→", with: "to")
            .replacingOccurrences(of: "…", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func speak(_ text: String) {
        let words = Self.spoken(text)
        stop()
        guard !words.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: words)
        utterance.voice = Self.voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        current = utterance
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        current = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        isSpeaking = false
    }

    private func ended(_ utterance: AVSpeechUtterance) {
        guard current === utterance else { return }
        current = nil
        isSpeaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.ended(utterance) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.ended(utterance) }
    }
}
