import Foundation
import SwiftUI

@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: GenerationSettings {
        didSet { if settings != oldValue { persist() } }
    }
    @Published var anthropicKey: String {
        didSet { if anthropicKey != oldValue { SecretStore.write(anthropicKey, account: "anthropic") } }
    }
    @Published var openAIKey: String {
        didSet { if openAIKey != oldValue { SecretStore.write(openAIKey, account: "openai-compatible") } }
    }
    @Published var hasSeenOnboarding: Bool {
        didSet { defaults.set(hasSeenOnboarding, forKey: Keys.onboarding) }
    }

    private enum Keys {
        static let settings = "atelier.settings.v1"
        static let onboarding = "atelier.onboarding.seen"
    }

    private let defaults: UserDefaults
    private let persistent: Bool

    init(uiTestMode: Bool) {
        persistent = !uiTestMode
        defaults = .standard
        if uiTestMode {
            SecretStore.inMemoryOnly = true
            var demo = GenerationSettings()
            demo.provider = .demo
            settings = demo
            anthropicKey = ""
            openAIKey = ""
            hasSeenOnboarding = true
        } else {
            if let data = defaults.data(forKey: Keys.settings),
               let stored = try? JSONDecoder().decode(GenerationSettings.self, from: data) {
                settings = stored
            } else {
                settings = GenerationSettings()
            }
            anthropicKey = SecretStore.read("anthropic")
            openAIKey = SecretStore.read("openai-compatible")
            hasSeenOnboarding = defaults.bool(forKey: Keys.onboarding)
        }
    }

    private func persist() {
        guard persistent, let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Keys.settings)
    }

    /// True when the selected provider has everything it needs to answer.
    var isConfigured: Bool {
        switch settings.provider {
        case .anthropic:
            return !anthropicKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !settings.resolvedAnthropicModel.isEmpty
        case .openAICompatible:
            return !settings.openAIModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !settings.openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .demo:
            return true
        }
    }

    var activeKey: String {
        switch settings.provider {
        case .anthropic: return anthropicKey.trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAICompatible: return openAIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        case .demo: return ""
        }
    }
}
