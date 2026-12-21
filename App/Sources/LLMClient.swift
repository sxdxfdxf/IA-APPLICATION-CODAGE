import Foundation

enum LLMError: LocalizedError {
    case missingKey
    case configuration(String)
    case http(status: Int, message: String)
    case stream(String)

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return "Aucune clé API n'est configurée. Ajoute-la dans les Réglages."
        case .configuration(let message):
            return message
        case .http(let status, let message):
            let detail = message.isEmpty ? "" : "\n\n« \(message) »"
            switch status {
            case 401:
                return "La clé API a été refusée. Vérifie-la dans les Réglages.\(detail)"
            case 402:
                return "Le compte API n'a plus de crédit.\(detail)"
            case 403:
                return "Cette clé n'a pas accès à ce modèle ou à ce service.\(detail)"
            case 404:
                return "Modèle ou adresse introuvable. Vérifie le nom du modèle dans les Réglages.\(detail)"
            case 413:
                return "La demande est trop volumineuse pour ce modèle.\(detail)"
            case 429:
                return "Trop de demandes ou quota atteint. Patiente un instant puis réessaie.\(detail)"
            case 500...599:
                return "Le service d'IA est momentanément indisponible (erreur \(status)). Réessaie dans un instant.\(detail)"
            default:
                return "Le service d'IA a refusé la demande (erreur \(status)).\(detail)"
            }
        case .stream(let message):
            return "La génération a été interrompue par le service.\n\n« \(message) »"
        }
    }
}

/// Streams a completion from the configured provider as provider-independent events.
enum LLMClient {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        // Powerful models can think for several minutes before the first byte.
        configuration.timeoutIntervalForRequest = 900
        configuration.timeoutIntervalForResource = 7200
        configuration.waitsForConnectivity = true
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    private static let retryableStatuses: Set<Int> = [408, 429, 500, 502, 503, 504, 529]

    static func stream(settings: GenerationSettings,
                       apiKey: String,
                       system: String,
                       messages: [WireMessage]) -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    switch settings.provider {
                    case .demo:
                        try await DemoProvider.run(messages: messages, continuation: continuation)
                    case .anthropic:
                        try await runAnthropic(settings: settings, apiKey: apiKey, system: system,
                                               messages: messages, continuation: continuation)
                    case .openAICompatible:
                        try await runOpenAI(settings: settings, apiKey: apiKey, system: system,
                                            messages: messages, continuation: continuation)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Anthropic

    private static func runAnthropic(settings: GenerationSettings, apiKey: String, system: String,
                                     messages: [WireMessage],
                                     continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation) async throws {
        guard !apiKey.isEmpty else { throw LLMError.missingKey }
        var minimal = false
        var attempt = 0

        while true {
            attempt += 1
            let request: LLMRequest
            do {
                request = try RequestBuilder.anthropic(apiKey: apiKey, settings: settings, system: system,
                                                       messages: messages, minimal: minimal)
            } catch {
                throw LLMError.configuration("Aucun modèle n'est sélectionné. Choisis-en un dans les Réglages.")
            }
            let (bytes, response) = try await session.bytes(for: urlRequest(request))
            guard let http = response as? HTTPURLResponse else {
                throw LLMError.stream("Réponse inattendue du serveur.")
            }

            if http.statusCode != 200 {
                let body = try await collect(bytes)
                let message = anthropicMessage(from: body)
                // The full request uses recent optional parameters. If the API
                // rejects it, fall back once to the plain request shape.
                if http.statusCode == 400, !minimal,
                   ModelCatalog.option(for: settings.resolvedAnthropicModel) != nil {
                    minimal = true
                    continue
                }
                if retryableStatuses.contains(http.statusCode), attempt < 3 {
                    try await Task.sleep(nanoseconds: retryDelay(http, attempt: attempt))
                    continue
                }
                throw LLMError.http(status: http.statusCode, message: message)
            }

            for try await line in bytes.lines {
                guard let payload = SSE.payload(fromLine: line) else { continue }
                for event in AnthropicStreamDecoder.decode(payload) {
                    if case .failure(let message) = event { throw LLMError.stream(message) }
                    continuation.yield(event)
                }
            }
            return
        }
    }

    private static func anthropicMessage(from body: String) -> String {
        guard let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(body.prefix(300))
        }
        return AnthropicStreamDecoder.errorMessage(object)
    }

    // MARK: - OpenAI-compatible

    private static func runOpenAI(settings: GenerationSettings, apiKey: String, system: String,
                                  messages: [WireMessage],
                                  continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation) async throws {
        let request: LLMRequest
        do {
            request = try RequestBuilder.openAI(apiKey: apiKey, settings: settings, system: system, messages: messages)
        } catch RequestBuilderError.invalidBaseURL {
            throw LLMError.configuration("L'adresse du service n'est pas valide. Exemple : https://openrouter.ai/api/v1")
        } catch {
            throw LLMError.configuration("Aucun modèle n'est indiqué. Renseigne son nom dans les Réglages.")
        }

        var attempt = 0
        while true {
            attempt += 1
            let (bytes, response) = try await session.bytes(for: urlRequest(request))
            guard let http = response as? HTTPURLResponse else {
                throw LLMError.stream("Réponse inattendue du serveur.")
            }
            if !(200...299).contains(http.statusCode) {
                let body = try await collect(bytes)
                if retryableStatuses.contains(http.statusCode), attempt < 3 {
                    try await Task.sleep(nanoseconds: retryDelay(http, attempt: attempt))
                    continue
                }
                throw LLMError.http(status: http.statusCode,
                                    message: OpenAIStreamDecoder.errorMessage(fromBody: body) ?? String(body.prefix(300)))
            }

            var stopped = false
            for try await line in bytes.lines {
                guard let payload = SSE.payload(fromLine: line) else { continue }
                for event in OpenAIStreamDecoder.decode(payload) {
                    if case .failure(let message) = event { throw LLMError.stream(message) }
                    if case .stop = event { stopped = true }
                    continuation.yield(event)
                }
            }
            if !stopped { continuation.yield(.stop(reason: "end_turn")) }
            return
        }
    }

    // MARK: - Helpers

    private static func urlRequest(_ request: LLMRequest) -> URLRequest {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = "POST"
        urlRequest.httpBody = request.body
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        return urlRequest
    }

    private static func collect(_ bytes: URLSession.AsyncBytes, limit: Int = 16_000) async throws -> String {
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count >= limit { break }
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func retryDelay(_ response: HTTPURLResponse, attempt: Int) -> UInt64 {
        var seconds = Double(attempt) * 2.5
        if let header = response.value(forHTTPHeaderField: "retry-after"), let value = Double(header) {
            seconds = min(max(value, 1), 20)
        }
        return UInt64(seconds * 1_000_000_000)
    }
}
