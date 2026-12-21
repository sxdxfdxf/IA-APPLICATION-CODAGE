import Foundation
import SwiftUI
import UIKit

/// Runs one project's conversation with the AI: sends the request, follows the
/// stream, and turns the reply into a new version of the app.
@MainActor
final class GenerationEngine: ObservableObject {
    enum Phase: Equatable {
        case idle
        case connecting
        case thinking
        case writing
        case finishing
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var liveProse = ""
    @Published private(set) var liveThinking = ""
    @Published private(set) var liveCodeTail: [String] = []
    @Published private(set) var liveLineCount = 0
    @Published private(set) var startedAt: Date?
    /// Changes each time a new version is delivered, so views can react.
    @Published private(set) var deliveredVersionID: UUID?

    let projectID: UUID
    private let store: ProjectStore
    private let settingsStore: SettingsStore
    private var task: Task<Void, Never>?

    private static let maxContinuations = 6

    init(projectID: UUID, store: ProjectStore, settingsStore: SettingsStore) {
        self.projectID = projectID
        self.store = store
        self.settingsStore = settingsStore
    }

    var isRunning: Bool { phase != .idle }

    var phaseLabel: String {
        switch phase {
        case .idle: return ""
        case .connecting: return "Connexion à l'IA…"
        case .thinking: return "L'IA réfléchit…"
        case .writing: return "Écriture du code…"
        case .finishing: return "Finalisation…"
        }
    }

    // MARK: - Commands

    /// Sends a request. With `recordUserMessage` false, the request replays the
    /// last user message (retry) instead of adding a new one to the conversation.
    func send(_ request: String, imageJPEGBase64: String? = nil, recordUserMessage: Bool = true) {
        let trimmed = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isRunning, !trimmed.isEmpty, store.project(projectID) != nil else { return }

        var history = store.project(projectID)?.messages ?? []
        if recordUserMessage {
            store.update(projectID) { project in
                project.messages.append(ChatMessage(role: .user, text: trimmed, hasImage: imageJPEGBase64 != nil))
            }
        } else if let last = history.last(where: { $0.kind == .normal }), last.role == .user {
            // The replayed request is already the last user turn: do not send it twice.
            history.removeAll { $0.id == last.id }
        }

        phase = .connecting
        liveProse = ""
        liveThinking = ""
        liveCodeTail = []
        liveLineCount = 0
        startedAt = Date()

        let settings = settingsStore.settings
        let apiKey = settingsStore.activeKey
        task = Task { [weak self] in
            guard let self else { return }
            let background = BackgroundGuard()
            await self.run(request: trimmed, image: imageJPEGBase64, history: history, settings: settings, apiKey: apiKey)
            background.end()
        }
    }

    func stop() {
        task?.cancel()
    }

    /// Replays the last user request after a failure.
    func retryLast() {
        guard let project = store.project(projectID),
              let lastUser = project.messages.last(where: { $0.role == .user && $0.kind == .normal }) else { return }
        send(lastUser.text, recordUserMessage: false)
    }

    // MARK: - Run

    private struct Segment {
        var text = ""
        var stopReason: String?
        var usage = TokenUsage()
    }

    private func run(request: String, image: String?, history: [ChatMessage],
                     settings: GenerationSettings, apiKey: String) async {
        let currentHTML = store.html(for: projectID)
        let versionNumber = store.project(projectID)?.currentVersion?.number
        var wire = ConversationBuilder.build(history: history, request: request, imageJPEGBase64: image,
                                             currentHTML: currentHTML, versionNumber: versionNumber)
        var fullText = ""
        var usage = TokenUsage()
        var continuations = 0
        var repaired = false
        var proseBeforeRepair = ""

        do {
            while true {
                let segment = try await streamSegment(settings: settings, apiKey: apiKey, wire: wire, prefix: fullText)
                usage = usage + segment.usage
                fullText += fullText.isEmpty ? segment.text : Self.trimContinuation(segment.text)

                if segment.stopReason == "max_tokens", continuations < Self.maxContinuations, !segment.text.isEmpty {
                    continuations += 1
                    ConversationBuilder.append(WireMessage(role: .assistant, text: segment.text), to: &wire)
                    ConversationBuilder.append(WireMessage(role: .user, text: Prompts.continuation), to: &wire)
                    continue
                }

                if segment.stopReason == "refusal", ResponseParser.parse(fullText).html == nil {
                    finish(error: "Le modèle a refusé de répondre à cette demande. Reformule-la, ou choisis un autre modèle dans les Réglages.", usage: usage)
                    return
                }

                phase = .finishing
                let parsed = ResponseParser.parse(fullText)
                let prose = [proseBeforeRepair, parsed.prose].filter { !$0.isEmpty }.joined(separator: "\n\n")

                if let html = parsed.html {
                    guard parsed.htmlIsComplete else {
                        finish(error: "La réponse s'est arrêtée avant la fin du code. Appuie sur Réessayer pour relancer la création.", usage: usage)
                        return
                    }
                    deliver(html: html, prose: prose, request: request,
                            origin: currentHTML == nil ? .generated : .edited, usage: usage)
                    return
                }

                if !parsed.edits.isEmpty {
                    guard let currentHTML else {
                        finish(error: "L'IA a proposé des modifications alors qu'aucune application n'existe encore. Appuie sur Réessayer.", usage: usage)
                        return
                    }
                    let outcome = EditApplier.apply(parsed.edits, to: currentHTML)
                    if outcome.failed.isEmpty {
                        deliver(html: outcome.html, prose: prose, request: request, origin: .edited, usage: usage)
                        return
                    }
                    if !repaired {
                        // Some edits did not match: ask once for the whole document instead.
                        repaired = true
                        proseBeforeRepair = parsed.prose
                        ConversationBuilder.append(WireMessage(role: .assistant, text: fullText), to: &wire)
                        ConversationBuilder.append(
                            WireMessage(role: .user, text: Prompts.repair(failedCount: outcome.failed.count, totalCount: parsed.edits.count)),
                            to: &wire)
                        fullText = ""
                        continuations = 0
                        phase = .connecting
                        continue
                    }
                    finish(error: "Les modifications proposées n'ont pas pu être appliquées au code. Appuie sur Réessayer, ou reformule ta demande.", usage: usage)
                    return
                }

                // A plain answer, without code.
                if prose.isEmpty {
                    finish(error: "L'IA n'a rien répondu. Appuie sur Réessayer.", usage: usage)
                } else {
                    finish(prose: prose, versionID: nil, usage: usage)
                }
                return
            }
        } catch is CancellationError {
            finish(notice: "Création arrêtée.", usage: usage)
        } catch let error as URLError where error.code == .cancelled {
            finish(notice: "Création arrêtée.", usage: usage)
        } catch let error as URLError {
            let message: String
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                message = "La connexion Internet a été perdue. Vérifie le réseau puis appuie sur Réessayer."
            case .timedOut:
                message = "Le service d'IA met trop de temps à répondre. Appuie sur Réessayer."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                message = "Impossible de joindre le service d'IA. Vérifie la connexion et l'adresse du service."
            default:
                message = "Problème réseau : \(error.localizedDescription)"
            }
            finish(error: message, usage: usage)
        } catch {
            if Task.isCancelled {
                finish(notice: "Création arrêtée.", usage: usage)
            } else {
                finish(error: error.localizedDescription, usage: usage)
            }
        }
    }

    /// Streams one API response, updating the live display as text arrives.
    private func streamSegment(settings: GenerationSettings, apiKey: String,
                               wire: [WireMessage], prefix: String) async throws -> Segment {
        var segment = Segment()
        var lastRefresh = Date.distantPast
        var thinking = ""

        let stream = LLMClient.stream(settings: settings, apiKey: apiKey, system: Prompts.system, messages: wire)
        for try await event in stream {
            try Task.checkCancellation()
            switch event {
            case .text(let text):
                segment.text += text
                if Date().timeIntervalSince(lastRefresh) > 0.18 {
                    lastRefresh = Date()
                    refreshLive(prefix + segment.text)
                }
            case .thinking(let text):
                thinking += text
                if segment.text.isEmpty {
                    phase = .thinking
                    liveThinking = String(thinking.suffix(360))
                }
            case .usage(let input, let output):
                if let input { segment.usage.input = input }
                if let output { segment.usage.output = output }
            case .stop(let reason):
                segment.stopReason = reason
            case .model, .failure:
                break
            }
        }
        try Task.checkCancellation()
        refreshLive(prefix + segment.text)
        return segment
    }

    private func refreshLive(_ text: String) {
        let parsed = ResponseParser.parse(text)
        liveProse = parsed.prose
        liveCodeTail = parsed.codeTail
        liveLineCount = parsed.codeLineCount
        phase = parsed.codeLineCount > 0 ? .writing : .thinking
    }

    /// A continuation sometimes reopens the fence it was told to keep open.
    private static func trimContinuation(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        if let first = lines.first, first.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
            lines.removeFirst()
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Outcomes

    private func deliver(html: String, prose: String, request: String, origin: VersionOrigin, usage: TokenUsage) {
        let label = String(request.replacingOccurrences(of: "\n", with: " ").prefix(90))
        guard let version = store.addVersion(to: projectID, html: html, label: label, origin: origin) else {
            finish(error: "L'application n'a pas pu être enregistrée sur l'appareil (espace de stockage ?).", usage: usage)
            return
        }
        let text = prose.isEmpty ? "Ton application est prête." : prose
        finish(prose: text, versionID: version.id, usage: usage)
        deliveredVersionID = version.id
        Haptics.notify(.success)
    }

    private func finish(prose: String, versionID: UUID?, usage: TokenUsage) {
        record(ChatMessage(role: .assistant, text: prose, versionID: versionID, usage: usage), usage: usage)
    }

    private func finish(error: String, usage: TokenUsage) {
        record(ChatMessage(role: .assistant, text: error, kind: .error), usage: usage)
        Haptics.notify(.error)
    }

    private func finish(notice: String, usage: TokenUsage) {
        record(ChatMessage(role: .assistant, text: notice, kind: .notice), usage: usage)
    }

    private func record(_ message: ChatMessage, usage: TokenUsage) {
        store.update(projectID) { project in
            project.messages.append(message)
            project.totalUsage = project.totalUsage + usage
        }
        phase = .idle
        startedAt = nil
        liveProse = ""
        liveThinking = ""
        liveCodeTail = []
        liveLineCount = 0
        task = nil
    }
}

/// Asks iOS for extra time so a generation survives a short trip to the background.
@MainActor
private final class BackgroundGuard {
    private var identifier: UIBackgroundTaskIdentifier = .invalid

    init() {
        identifier = UIApplication.shared.beginBackgroundTask(withName: "atelier.generation") { [weak self] in
            Task { @MainActor in self?.end() }
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
