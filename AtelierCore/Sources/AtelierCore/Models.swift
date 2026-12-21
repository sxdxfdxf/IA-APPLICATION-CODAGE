import Foundation

// MARK: - Conversation

enum ChatRole: String, Codable {
    case user
    case assistant
}

enum MessageKind: String, Codable {
    case normal
    case error
    case notice
}

struct TokenUsage: Codable, Equatable {
    var input: Int = 0
    var output: Int = 0

    var total: Int { input + output }

    static func + (lhs: TokenUsage, rhs: TokenUsage) -> TokenUsage {
        TokenUsage(input: lhs.input + rhs.input, output: lhs.output + rhs.output)
    }
}

struct ChatMessage: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var role: ChatRole
    var text: String
    var createdAt: Date = Date()
    var kind: MessageKind = .normal
    /// Version of the app delivered by this assistant turn, if any.
    var versionID: UUID? = nil
    var usage: TokenUsage? = nil
    var hasImage: Bool = false
}

// MARK: - Projects

enum VersionOrigin: String, Codable {
    case generated
    case edited
    case manual
    case restored
}

struct AppVersion: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var number: Int
    var createdAt: Date = Date()
    var label: String
    var origin: VersionOrigin
    var byteCount: Int
    var lineCount: Int
}

struct AppProject: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    /// True once the user renamed the app; the generated title no longer replaces it.
    var hasCustomName: Bool = false
    var emoji: String = "✨"
    var colorHex: String = "#FF6B35"
    var summary: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var isFavorite: Bool = false
    var messages: [ChatMessage] = []
    var versions: [AppVersion] = []
    var currentVersionID: UUID? = nil
    var totalUsage: TokenUsage = TokenUsage()

    var currentVersion: AppVersion? {
        guard let currentVersionID else { return nil }
        return versions.first { $0.id == currentVersionID }
    }

    var hasApp: Bool { currentVersionID != nil }

    var nextVersionNumber: Int { (versions.map(\.number).max() ?? 0) + 1 }
}

// MARK: - Settings

enum ProviderKind: String, Codable, CaseIterable, Identifiable {
    case anthropic
    case openAICompatible
    case demo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .anthropic: return "Claude (Anthropic)"
        case .openAICompatible: return "Compatible OpenAI"
        case .demo: return "Démo hors ligne"
        }
    }
}

enum EffortLevel: String, Codable, CaseIterable, Identifiable {
    case low, medium, high, xhigh, max

    var id: String { rawValue }

    var title: String {
        switch self {
        case .low: return "Rapide"
        case .medium: return "Équilibré"
        case .high: return "Approfondi"
        case .xhigh: return "Très approfondi"
        case .max: return "Maximal"
        }
    }
}

struct ModelOption: Identifiable, Equatable {
    var id: String
    var name: String
    var tagline: String
    /// Accepts `thinking: {type: adaptive}` and `output_config.effort`.
    var supportsAdaptiveThinking: Bool
    /// Accepts the server-side refusal fallback (`fallbacks: "default"`).
    var supportsFallbacks: Bool
    var maxOutputTokens: Int
}

enum ModelCatalog {
    static let customID = "custom"

    static let anthropic: [ModelOption] = [
        ModelOption(id: "claude-opus-5-5", name: "Claude Opus 5.5",
                    tagline: "Recommandé — excellent en code, prix maîtrisé",
                    supportsAdaptiveThinking: true, supportsFallbacks: true, maxOutputTokens: 128_000),
        ModelOption(id: "claude-fable-5-2", name: "Claude Fable 5.2",
                    tagline: "Le plus puissant — pour les apps les plus ambitieuses",
                    supportsAdaptiveThinking: true, supportsFallbacks: true, maxOutputTokens: 128_000),
        ModelOption(id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5",
                    tagline: "Rapide et économique",
                    supportsAdaptiveThinking: true, supportsFallbacks: true, maxOutputTokens: 128_000),
        ModelOption(id: "claude-haiku-5-5", name: "Claude Haiku 5.5",
                    tagline: "Ultra rapide, coût minimal",
                    supportsAdaptiveThinking: true, supportsFallbacks: false, maxOutputTokens: 128_000),
    ]

    static func option(for id: String) -> ModelOption? {
        anthropic.first { $0.id == id }
    }
}

struct GenerationSettings: Codable, Equatable {
    var provider: ProviderKind = .anthropic
    /// One of `ModelCatalog.anthropic` ids, or `ModelCatalog.customID`.
    var anthropicModel: String = "claude-opus-5-5"
    var customAnthropicModel: String = ""
    var effort: EffortLevel = .high
    var maxOutputTokens: Int = 64_000
    var openAIBaseURL: String = "https://openrouter.ai/api/v1"
    var openAIModel: String = ""
    /// 0 = let the provider decide.
    var openAIMaxTokens: Int = 0

    /// The model id actually sent to the Anthropic API.
    var resolvedAnthropicModel: String {
        if anthropicModel == ModelCatalog.customID {
            return customAnthropicModel.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return anthropicModel
    }

    var modelDisplayName: String {
        switch provider {
        case .anthropic:
            if let option = ModelCatalog.option(for: anthropicModel) { return option.name }
            let custom = resolvedAnthropicModel
            return custom.isEmpty ? "Modèle personnalisé" : custom
        case .openAICompatible:
            let model = openAIModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return model.isEmpty ? "Modèle non défini" : model
        case .demo:
            return "Démo hors ligne"
        }
    }
}
