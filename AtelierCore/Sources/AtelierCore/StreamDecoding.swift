import Foundation

/// A provider-independent event extracted from a streaming response.
enum StreamEvent: Equatable {
    case text(String)
    case thinking(String)
    case usage(input: Int?, output: Int?)
    case stop(reason: String)
    case model(String)
    case failure(String)
}

enum SSE {
    /// Returns the payload of a `data:` line, or nil for any other line
    /// (event names, comments, keep-alives, blank lines).
    static func payload(fromLine line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil }
        var payload = Substring(line.dropFirst(5))
        if payload.hasPrefix(" ") { payload = payload.dropFirst() }
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private func jsonObject(_ payload: String) -> [String: Any]? {
    guard let data = payload.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return object
}

private func intValue(_ any: Any?) -> Int? {
    if let number = any as? NSNumber { return number.intValue }
    return any as? Int
}

/// Decodes the Anthropic Messages API event stream.
enum AnthropicStreamDecoder {
    static func decode(_ payload: String) -> [StreamEvent] {
        guard let object = jsonObject(payload), let type = object["type"] as? String else { return [] }
        switch type {
        case "message_start":
            var events: [StreamEvent] = []
            if let message = object["message"] as? [String: Any] {
                if let model = message["model"] as? String { events.append(.model(model)) }
                if let usage = message["usage"] as? [String: Any], let input = totalInput(usage) {
                    events.append(.usage(input: input, output: nil))
                }
            }
            return events
        case "content_block_start":
            if let block = object["content_block"] as? [String: Any],
               block["type"] as? String == "text",
               let text = block["text"] as? String, !text.isEmpty {
                return [.text(text)]
            }
            return []
        case "content_block_delta":
            guard let delta = object["delta"] as? [String: Any],
                  let deltaType = delta["type"] as? String else { return [] }
            switch deltaType {
            case "text_delta":
                if let text = delta["text"] as? String, !text.isEmpty { return [.text(text)] }
            case "thinking_delta":
                if let thinking = delta["thinking"] as? String, !thinking.isEmpty { return [.thinking(thinking)] }
            default:
                break
            }
            return []
        case "message_delta":
            var events: [StreamEvent] = []
            if let usage = object["usage"] as? [String: Any] {
                let output = intValue(usage["output_tokens"])
                let input = usage["input_tokens"] != nil ? totalInput(usage) : nil
                if output != nil || input != nil {
                    events.append(.usage(input: input, output: output))
                }
            }
            if let delta = object["delta"] as? [String: Any],
               let reason = delta["stop_reason"] as? String {
                events.append(.stop(reason: reason))
            }
            return events
        case "error":
            return [.failure(errorMessage(object))]
        default:
            return []
        }
    }

    private static func totalInput(_ usage: [String: Any]) -> Int? {
        let parts = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"]
            .compactMap { intValue(usage[$0]) }
        return parts.isEmpty ? nil : parts.reduce(0, +)
    }

    /// Extracts a human-readable message from an Anthropic error body or event.
    static func errorMessage(_ object: [String: Any]) -> String {
        if let error = object["error"] as? [String: Any] {
            let type = error["type"] as? String
            let message = error["message"] as? String
            switch (type, message) {
            case let (type?, message?): return "\(type) : \(message)"
            case let (nil, message?): return message
            case let (type?, nil): return type
            default: break
            }
        }
        return "Erreur inconnue du service."
    }
}

/// Decodes the OpenAI-compatible chat completions stream.
enum OpenAIStreamDecoder {
    static func decode(_ payload: String) -> [StreamEvent] {
        if payload == "[DONE]" { return [] }
        guard let object = jsonObject(payload) else { return [] }
        var events: [StreamEvent] = []

        if let error = object["error"] {
            if let dict = error as? [String: Any], let message = dict["message"] as? String {
                return [.failure(message)]
            }
            if let message = error as? String { return [.failure(message)] }
            return [.failure("Erreur inconnue du service.")]
        }

        if let model = object["model"] as? String, !model.isEmpty {
            events.append(.model(model))
        }
        if let choices = object["choices"] as? [[String: Any]], let choice = choices.first {
            if let delta = choice["delta"] as? [String: Any] {
                if let reasoning = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String),
                   !reasoning.isEmpty {
                    events.append(.thinking(reasoning))
                }
                if let content = delta["content"] as? String, !content.isEmpty {
                    events.append(.text(content))
                }
            }
            if let finish = choice["finish_reason"] as? String {
                switch finish {
                case "length": events.append(.stop(reason: "max_tokens"))
                case "content_filter": events.append(.stop(reason: "refusal"))
                default: events.append(.stop(reason: "end_turn"))
                }
            }
        }
        if let usage = object["usage"] as? [String: Any] {
            let input = intValue(usage["prompt_tokens"])
            let output = intValue(usage["completion_tokens"])
            if input != nil || output != nil {
                events.append(.usage(input: input, output: output))
            }
        }
        return events
    }

    static func errorMessage(fromBody body: String) -> String? {
        guard let object = jsonObject(body) else { return nil }
        if let error = object["error"] as? [String: Any], let message = error["message"] as? String {
            return message
        }
        if let message = object["message"] as? String { return message }
        return nil
    }
}
