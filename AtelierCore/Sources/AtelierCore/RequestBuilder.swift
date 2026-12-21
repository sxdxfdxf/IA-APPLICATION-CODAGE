import Foundation

/// One message as sent on the wire, independent of provider.
struct WireMessage: Equatable {
    var role: ChatRole
    var text: String
    var imageJPEGBase64: String? = nil
}

struct LLMRequest {
    var url: URL
    var headers: [String: String]
    var body: Data
}

enum RequestBuilderError: Error, Equatable {
    case missingModel
    case invalidBaseURL
}

enum RequestBuilder {
    static let anthropicVersion = "2026-10-21"
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    /// Builds a streaming Messages API request.
    ///
    /// `minimal` drops every optional parameter (thinking display, effort,
    /// refusal fallback). It is the retry shape used when the API rejects the
    /// full request with a 400, e.g. for a custom or older model id.
    static func anthropic(apiKey: String,
                          settings: GenerationSettings,
                          system: String,
                          messages: [WireMessage],
                          minimal: Bool = false) throws -> LLMRequest {
        let model = settings.resolvedAnthropicModel
        guard !model.isEmpty else { throw RequestBuilderError.missingModel }
        let option = ModelCatalog.option(for: model)

        var maxTokens = max(1024, settings.maxOutputTokens)
        if let option { maxTokens = min(maxTokens, option.maxOutputTokens) }

        var body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "stream": true,
            "system": [[
                "type": "text",
                "text": system,
                "cache_control": ["type": "ephemeral"],
            ] as [String: Any]],
            "messages": messages.map(anthropicMessage),
        ]

        var headers = [
            "content-type": "application/json",
            "accept": "text/event-stream",
            "x-api-key": apiKey,
            "anthropic-version": anthropicVersion,
        ]

        if !minimal, let option {
            if option.supportsAdaptiveThinking {
                body["thinking"] = ["type": "adaptive", "display": "summarized"]
                body["output_config"] = ["effort": settings.effort.rawValue]
            }
            if option.supportsFallbacks {
                body["fallbacks"] = "default"
                headers["anthropic-beta"] = fallbackBeta
            }
        }

        let data = try JSONSerialization.data(withJSONObject: body)
        return LLMRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, headers: headers, body: data)
    }

    private static func anthropicMessage(_ message: WireMessage) -> [String: Any] {
        var content: [[String: Any]] = []
        if let image = message.imageJPEGBase64, message.role == .user {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": "image/jpeg", "data": image],
            ])
        }
        content.append(["type": "text", "text": message.text.isEmpty ? "(message vide)" : message.text])
        return ["role": message.role.rawValue, "content": content]
    }

    /// Builds a streaming request for any OpenAI-compatible chat completions endpoint.
    static func openAI(apiKey: String,
                       settings: GenerationSettings,
                       system: String,
                       messages: [WireMessage]) throws -> LLMRequest {
        let model = settings.openAIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw RequestBuilderError.missingModel }

        var base = settings.openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if base.hasSuffix("/chat/completions") { base.removeLast("/chat/completions".count) }
        guard let url = URL(string: base + "/chat/completions"),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.host != nil
        else { throw RequestBuilderError.invalidBaseURL }

        var wire: [[String: Any]] = [["role": "system", "content": system]]
        for message in messages {
            let text = message.text.isEmpty ? "(message vide)" : message.text
            if let image = message.imageJPEGBase64, message.role == .user {
                wire.append([
                    "role": "user",
                    "content": [
                        ["type": "text", "text": text],
                        ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(image)"]],
                    ] as [[String: Any]],
                ])
            } else {
                wire.append(["role": message.role.rawValue, "content": text])
            }
        }

        var body: [String: Any] = [
            "model": model,
            "stream": true,
            "stream_options": ["include_usage": true],
            "messages": wire,
        ]
        if settings.openAIMaxTokens > 0 {
            body["max_tokens"] = settings.openAIMaxTokens
        }

        var headers = [
            "content-type": "application/json",
            "accept": "text/event-stream",
        ]
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty { headers["authorization"] = "Bearer \(key)" }

        let data = try JSONSerialization.data(withJSONObject: body)
        return LLMRequest(url: url, headers: headers, body: data)
    }
}
