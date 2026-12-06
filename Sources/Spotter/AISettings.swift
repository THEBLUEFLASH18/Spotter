import Foundation
import SwiftUI

/// The AI services Spotter can ask to plan a session, using the user's own API key.
enum AIProvider: String, CaseIterable, Identifiable {
    case claude
    case openai

    var id: String { rawValue }
    var title: String { self == .claude ? "Claude" : "ChatGPT" }
    var company: String { self == .claude ? "Anthropic" : "OpenAI" }
    var keyAccount: String { "\(rawValue)-api-key" }
    var keyPlaceholder: String { self == .claude ? "sk-ant-…" : "sk-…" }
    /// Where a user creates a key.
    var keysPage: URL {
        URL(string: self == .claude
            ? "https://platform.claude.com/settings/keys"
            : "https://platform.openai.com/api-keys")!
    }
    var models: [AIModel] { self == .claude ? AIModel.claude : AIModel.openai }
    var defaultModel: String { models[0].id }
}

struct AIModel: Identifiable, Hashable {
    let id: String
    let label: String
}

/// Which provider and model to use, and whether a key is stored for each.
@MainActor
final class AISettings: ObservableObject {
    @Published var provider: AIProvider {
        didSet { UserDefaults.standard.set(provider.rawValue, forKey: "aiProvider") }
    }
    /// Whether the learner lets Spotter take screenshots and send them to the AI, to point at things.
    /// Off until they switch it on.
    @Published var seesScreen: Bool {
        didSet { UserDefaults.standard.set(seesScreen, forKey: "aiSeesScreen") }
    }
    /// Whether Spotter asks the AI to look at the learner's work before moving to the next step.
    @Published var checksWork: Bool {
        didSet { UserDefaults.standard.set(checksWork, forKey: "aiChecksWork") }
    }
    /// Whether pointing uses the provider's lightest model instead of the chosen one: far cheaper, and
    /// possibly less exact on small targets. Off until the learner switches it on.
    @Published var lighterPointing: Bool {
        didSet { UserDefaults.standard.set(lighterPointing, forKey: "aiLighterPointing") }
    }
    @Published private var models: [AIProvider: String] = [:]
    @Published private(set) var hasKey: [AIProvider: Bool] = [:]
    /// Keys read this launch, so the Keychain is asked at most once per provider.
    private var cache: [AIProvider: String] = [:]

    init() {
        let saved = UserDefaults.standard.string(forKey: "aiProvider").flatMap(AIProvider.init(rawValue:))
        provider = saved ?? .claude
        seesScreen = UserDefaults.standard.bool(forKey: "aiSeesScreen")
        checksWork = UserDefaults.standard.object(forKey: "aiChecksWork") as? Bool ?? true
        lighterPointing = UserDefaults.standard.bool(forKey: "aiLighterPointing")
        for p in AIProvider.allCases {
            let stored = UserDefaults.standard.string(forKey: "aiModel.\(p.rawValue)")
            // Fall back to the default if a stored model is no longer offered.
            models[p] = p.models.contains { $0.id == stored } ? stored : p.defaultModel
            hasKey[p] = UserDefaults.standard.bool(forKey: "aiHasKey.\(p.rawValue)")
        }
    }

    func model(for provider: AIProvider) -> String { models[provider] ?? provider.defaultModel }

    func setModel(_ id: String, for provider: AIProvider) {
        models[provider] = id
        UserDefaults.standard.set(id, forKey: "aiModel.\(provider.rawValue)")
    }

    /// Reads the stored key without blocking the interface, even if macOS asks the user to allow access.
    func loadKey(for provider: AIProvider) async -> Keychain.ReadResult {
        if let cached = cache[provider] { return .value(cached) }
        let account = provider.keyAccount
        let result = await Task.detached(priority: .userInitiated) { Keychain.read(account) }.value
        switch result {
        case .value(let value):
            // Don't resurrect a key the user removed while the read was in flight.
            if hasKey[provider] == true { cache[provider] = value }
        case .notFound:
            // The item is gone (deleted in Keychain Access, say): stop claiming a key is saved.
            cache[provider] = nil
            setHasKey(false, for: provider)
        case .denied:
            break
        }
        return result
    }

    @discardableResult
    func saveKey(_ raw: String, for provider: AIProvider) -> Bool {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, Keychain.save(value, account: provider.keyAccount) else { return false }
        cache[provider] = value
        setHasKey(true, for: provider)
        return true
    }

    func removeKey(for provider: AIProvider) {
        Keychain.delete(provider.keyAccount)
        cache[provider] = nil
        setHasKey(false, for: provider)
    }

    /// Only a yes/no flag is kept outside the Keychain, so launching never triggers a Keychain prompt.
    private func setHasKey(_ value: Bool, for provider: AIProvider) {
        hasKey[provider] = value
        UserDefaults.standard.set(value, forKey: "aiHasKey.\(provider.rawValue)")
    }
}
