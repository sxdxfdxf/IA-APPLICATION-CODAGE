import Foundation

/// An offline stand-in for the AI, used by the demo mode and the UI tests.
/// It replays a bundled app through the same streaming path as a real model.
enum DemoProvider {
    static var fast = false

    private static let palette = ["#FF6B35", "#3B82F6", "#10B981", "#8B5CF6", "#EC4899"]

    static func run(messages: [WireMessage],
                    continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation) async throws {
        let request = messages.last?.text ?? ""
        let reply = makeReply(for: request)

        continuation.yield(.model("demo"))
        try await pause(0.5)
        for chunk in ["L'utilisateur veut voir comment l'Atelier fonctionne. ", "Je prépare une application d'exemple complète."] {
            continuation.yield(.thinking(chunk))
            try await pause(0.35)
        }

        // Stream in small slices, like tokens arriving from a model.
        let characters = Array(reply)
        let step = fast ? 600 : 90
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
        let scaled = fast ? seconds * 0.15 : seconds
        try await Task.sleep(nanoseconds: UInt64(scaled * 1_000_000_000))
    }

    static func makeReply(for request: String) -> String {
        let demoHTML = bundledApp()
        let wantsFullDocument = request.contains("forme A")

        // An app already exists: answer with a targeted edit of its accent colour.
        if request.contains("<application_actuelle"), !wantsFullDocument,
           let line = request.components(separatedBy: "\n").first(where: { $0.contains("--accent:") && $0.contains("#") }),
           let current = palette.first(where: { line.uppercased().contains($0) }) {
            let next = palette[((palette.firstIndex(of: current) ?? 0) + 1) % palette.count]
            let themeLine = "<meta name=\"theme-color\" content=\"\(current)\">"
            var edits = """
            <<<<<<< SEARCH
            \(line)
            =======
            \(line.replacingOccurrences(of: current, with: next, options: .caseInsensitive))
            >>>>>>> REPLACE
            """
            if request.contains(themeLine) {
                edits += """

                <<<<<<< SEARCH
                \(themeLine)
                =======
                <meta name="theme-color" content="\(next)">
                >>>>>>> REPLACE
                """
            }
            return """
            Mode démo : je simule une modification ciblée en changeant la couleur principale de l'application.

            ```edit
            \(edits)
            ```

            La couleur d'accent a été remplacée. Avec une vraie clé API (Réglages), l'IA applique n'importe quelle demande : nouvelles fonctions, nouveau design, corrections.
            """
        }

        return """
        Mode démo : je simule la création d'une application d'exemple, un minuteur de concentration avec sa liste de tâches.

        ```html
        \(demoHTML)
        ```

        L'application d'exemple est prête : minuteur avec anneau animé, trois modes, compteur de sessions et tâches enregistrées sur l'appareil. Ajoute ta clé API dans les Réglages pour que l'IA crée tes propres applications à partir de tes idées.
        """
    }

    private static func bundledApp() -> String {
        guard let url = Bundle.main.url(forResource: "DemoApp", withExtension: "html"),
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            return "<!DOCTYPE html>\n<html lang=\"fr\"><head><meta charset=\"utf-8\"><title>Démo</title></head><body><h1>Démo</h1></body></html>"
        }
        return html.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
