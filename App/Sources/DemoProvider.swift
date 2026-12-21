import Foundation

/// An offline stand-in for the AI, used by the demo mode and the UI tests.
/// It replays a bundled app through the same streaming path as a real model.
enum DemoProvider {
    static var fast = false

    static func run(messages: [WireMessage],
                    continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation) async throws {
        let request = messages.last?.text ?? ""
        let reply = DemoScript.reply(for: request, demoHTML: bundledApp())

        continuation.yield(.model("demo"))
        try await pause(0.5)
        for chunk in ["L'utilisateur veut voir comment l'Atelier fonctionne. ", "Je prépare une application d'exemple complète."] {
            continuation.yield(.thinking(chunk))
            try await pause(0.35)
        }

        // Stream in small slices, like tokens arriving from a model.
        let characters = Array(reply)
        let step = fast ? 260 : 90
        var index = 0
        while index < characters.count {
            try Task.checkCancellation()
            let end = min(index + step, characters.count)
            continuation.yield(.text(String(characters[index..<end])))
            index = end
            try await pause(0.03)
        }
        continuation.yield(.usage(input: request.count / 4, output: reply.count / 4))
        continuation.yield(.stop(reason: "end_turn"))
    }

    private static func pause(_ seconds: Double) async throws {
        let scaled = fast ? seconds * 0.6 : seconds
        try await Task.sleep(nanoseconds: UInt64(scaled * 1_000_000_000))
    }

    private static func bundledApp() -> String {
        guard let url = Bundle.main.url(forResource: "DemoApp", withExtension: "html"),
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            return "<!DOCTYPE html>\n<html lang=\"fr\"><head><meta charset=\"utf-8\"><title>Démo</title></head><body><h1>Démo</h1></body></html>"
        }
        return html
    }
}
