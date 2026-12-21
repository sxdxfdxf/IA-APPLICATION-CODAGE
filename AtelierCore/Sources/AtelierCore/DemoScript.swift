import Foundation

/// The scripted replies of the offline demo mode. They follow the same output
/// contract as a real model, so the demo exercises the real parsing path.
enum DemoScript {
    static let palette = ["#FF6B35", "#3B82F6", "#10B981", "#8B5CF6", "#EC4899"]

    /// - Parameters:
    ///   - request: the final user turn, as built by `Prompts.userTurn`.
    ///   - demoHTML: the bundled example app.
    static func reply(for request: String, demoHTML: String) -> String {
        let wantsFullDocument = request.contains("forme A")

        // An app already exists: answer with a targeted edit of its accent colour.
        if request.contains("<application_actuelle"), !wantsFullDocument,
           let line = request.components(separatedBy: "\n").first(where: { $0.contains("--accent:") && $0.contains("#") }),
           let current = palette.first(where: { line.uppercased().contains($0) }) {
            let next = palette[((palette.firstIndex(of: current) ?? 0) + 1) % palette.count]
            let themeLine = "<meta name=\"theme-color\" content=\"\(current)\">"
            var blocks = [
                "<<<<<<< SEARCH",
                line,
                "=======",
                line.replacingOccurrences(of: current, with: next, options: .caseInsensitive),
                ">>>>>>> REPLACE",
            ]
            if request.contains(themeLine) {
                blocks += [
                    "<<<<<<< SEARCH",
                    themeLine,
                    "=======",
                    "<meta name=\"theme-color\" content=\"\(next)\">",
                    ">>>>>>> REPLACE",
                ]
            }
            return [
                "Mode démo : je simule une modification ciblée en changeant la couleur principale de l'application.",
                "",
                "```edit",
                blocks.joined(separator: "\n"),
                "```",
                "",
                "La couleur d'accent a été remplacée. Avec une vraie clé API (Réglages), l'IA applique n'importe quelle demande : nouvelles fonctions, nouveau design, corrections.",
            ].joined(separator: "\n")
        }

        return [
            "Mode démo : je simule la création d'une application d'exemple, un minuteur de concentration avec sa liste de tâches.",
            "",
            "```html",
            demoHTML.trimmingCharacters(in: .whitespacesAndNewlines),
            "```",
            "",
            "L'application d'exemple est prête : minuteur avec anneau animé, trois modes, compteur de sessions et tâches enregistrées sur l'appareil. Ajoute ta clé API dans les Réglages pour que l'IA crée tes propres applications à partir de tes idées.",
        ].joined(separator: "\n")
    }
}
