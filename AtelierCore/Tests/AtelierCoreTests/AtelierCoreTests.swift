import XCTest
@testable import AtelierCore

final class StreamDecodingTests: XCTestCase {
    func testSSEPayload() {
        XCTAssertEqual(SSE.payload(fromLine: "data: {\"a\":1}"), "{\"a\":1}")
        XCTAssertEqual(SSE.payload(fromLine: "data:{\"a\":1}"), "{\"a\":1}")
        XCTAssertNil(SSE.payload(fromLine: "event: message_start"))
        XCTAssertNil(SSE.payload(fromLine: ": keep-alive"))
        XCTAssertNil(SSE.payload(fromLine: "data: "))
    }

    func testAnthropicStream() {
        let start = #"{"type":"message_start","message":{"id":"msg_1","model":"claude-opus-5-5","usage":{"input_tokens":10,"cache_read_input_tokens":90,"output_tokens":1}}}"#
        XCTAssertEqual(AnthropicStreamDecoder.decode(start), [.model("claude-opus-5-5"), .usage(input: 100, output: nil)])

        let text = #"{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Bonjour \"toi\"\n"}}"#
        XCTAssertEqual(AnthropicStreamDecoder.decode(text), [.text("Bonjour \"toi\"\n")])

        let thinking = #"{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"Je planifie"}}"#
        XCTAssertEqual(AnthropicStreamDecoder.decode(thinking), [.thinking("Je planifie")])

        let signature = #"{"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"abc"}}"#
        XCTAssertEqual(AnthropicStreamDecoder.decode(signature), [])

        let fallback = #"{"type":"content_block_start","index":2,"content_block":{"type":"fallback","from":{"model":"a"},"to":{"model":"b"}}}"#
        XCTAssertEqual(AnthropicStreamDecoder.decode(fallback), [])

        let delta = #"{"type":"message_delta","delta":{"stop_reason":"max_tokens"},"usage":{"output_tokens":420}}"#
        XCTAssertEqual(AnthropicStreamDecoder.decode(delta), [.usage(input: nil, output: 420), .stop(reason: "max_tokens")])

        let error = #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#
        XCTAssertEqual(AnthropicStreamDecoder.decode(error), [.failure("overloaded_error : Overloaded")])

        XCTAssertEqual(AnthropicStreamDecoder.decode("{\"type\":\"ping\"}"), [])
        XCTAssertEqual(AnthropicStreamDecoder.decode("not json"), [])
    }

    func testOpenAIStream() {
        let chunk = #"{"id":"x","model":"gpt-x","choices":[{"index":0,"delta":{"content":"Salut"},"finish_reason":null}]}"#
        XCTAssertEqual(OpenAIStreamDecoder.decode(chunk), [.model("gpt-x"), .text("Salut")])

        let end = #"{"choices":[{"index":0,"delta":{},"finish_reason":"length"}],"usage":{"prompt_tokens":5,"completion_tokens":7}}"#
        XCTAssertEqual(OpenAIStreamDecoder.decode(end), [.stop(reason: "max_tokens"), .usage(input: 5, output: 7)])

        XCTAssertEqual(OpenAIStreamDecoder.decode("[DONE]"), [])
        XCTAssertEqual(OpenAIStreamDecoder.decode(#"{"error":{"message":"Clé invalide"}}"#), [.failure("Clé invalide")])
        XCTAssertEqual(OpenAIStreamDecoder.errorMessage(fromBody: #"{"error":{"message":"Nope","code":401}}"#), "Nope")
    }
}

final class RequestBuilderTests: XCTestCase {
    private func json(_ request: LLMRequest) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: request.body) as? [String: Any]) ?? [:]
    }

    func testAnthropicFullRequest() throws {
        var settings = GenerationSettings()
        settings.anthropicModel = "claude-opus-5-5"
        settings.effort = .xhigh
        settings.maxOutputTokens = 500_000
        let request = try RequestBuilder.anthropic(apiKey: "sk-test", settings: settings, system: "SYS",
                                                   messages: [WireMessage(role: .user, text: "Crée une app", imageJPEGBase64: "QUJD")])
        XCTAssertEqual(request.url.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.headers["x-api-key"], "sk-test")
        XCTAssertEqual(request.headers["anthropic-version"], "2026-10-21")
        XCTAssertEqual(request.headers["anthropic-beta"], "server-side-fallback-2026-07-01")

        let body = json(request)
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual(body["max_tokens"] as? Int, 128_000)
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual(body["fallbacks"] as? String, "default")
        XCTAssertEqual((body["thinking"] as? [String: Any])?["type"] as? String, "adaptive")
        XCTAssertEqual((body["output_config"] as? [String: Any])?["effort"] as? String, "xhigh")
        XCTAssertNil(body["temperature"])

        let messages = body["messages"] as? [[String: Any]]
        let content = messages?.first?["content"] as? [[String: Any]]
        XCTAssertEqual(content?.count, 2)
        XCTAssertEqual(content?.first?["type"] as? String, "image")
        XCTAssertEqual(content?.last?["text"] as? String, "Crée une app")

        let system = body["system"] as? [[String: Any]]
        XCTAssertEqual(system?.first?["text"] as? String, "SYS")
        XCTAssertNotNil(system?.first?["cache_control"])
    }

    func testAnthropicMinimalAndCustomModel() throws {
        var settings = GenerationSettings()
        let minimal = try RequestBuilder.anthropic(apiKey: "k", settings: settings, system: "S",
                                                   messages: [WireMessage(role: .user, text: "x")], minimal: true)
        let body = json(minimal)
        XCTAssertNil(body["thinking"])
        XCTAssertNil(body["output_config"])
        XCTAssertNil(body["fallbacks"])
        XCTAssertNil(minimal.headers["anthropic-beta"])

        settings.anthropicModel = ModelCatalog.customID
        XCTAssertThrowsError(try RequestBuilder.anthropic(apiKey: "k", settings: settings, system: "S", messages: []))
        settings.customAnthropicModel = " claude-haiku-4-5 "
        let custom = try RequestBuilder.anthropic(apiKey: "k", settings: settings, system: "S",
                                                  messages: [WireMessage(role: .user, text: "x")])
        let customBody = json(custom)
        XCTAssertEqual(customBody["model"] as? String, "claude-haiku-4-5")
        XCTAssertNil(customBody["thinking"])
        XCTAssertNil(customBody["fallbacks"])

        settings.anthropicModel = "claude-haiku-5-5"
        let haiku = try RequestBuilder.anthropic(apiKey: "k", settings: settings, system: "S",
                                                 messages: [WireMessage(role: .user, text: "x")])
        XCTAssertNil(json(haiku)["fallbacks"])
        XCTAssertNotNil(json(haiku)["thinking"])
    }

    func testOpenAIRequest() throws {
        var settings = GenerationSettings()
        settings.openAIBaseURL = "https://example.com/v1/"
        XCTAssertThrowsError(try RequestBuilder.openAI(apiKey: "k", settings: settings, system: "S", messages: []))
        settings.openAIModel = "some/model"
        let request = try RequestBuilder.openAI(apiKey: " k ", settings: settings, system: "S",
                                                messages: [WireMessage(role: .user, text: "Salut")])
        XCTAssertEqual(request.url.absoluteString, "https://example.com/v1/chat/completions")
        XCTAssertEqual(request.headers["authorization"], "Bearer k")
        let body = json(request)
        XCTAssertNil(body["max_tokens"])
        let messages = body["messages"] as? [[String: Any]]
        XCTAssertEqual(messages?.count, 2)
        XCTAssertEqual(messages?.first?["role"] as? String, "system")

        settings.openAIBaseURL = "not a url"
        XCTAssertThrowsError(try RequestBuilder.openAI(apiKey: "k", settings: settings, system: "S", messages: []))
        settings.openAIBaseURL = "http://192.168.1.10:11434/v1/chat/completions"
        let local = try RequestBuilder.openAI(apiKey: "", settings: settings, system: "S", messages: [])
        XCTAssertEqual(local.url.absoluteString, "http://192.168.1.10:11434/v1/chat/completions")
        XCTAssertNil(local.headers["authorization"])
    }
}

final class ResponseParserTests: XCTestCase {
    let document = """
    <!DOCTYPE html>
    <html lang="fr">
    <head><title>Compteur</title></head>
    <body><script>const fence = "```";</script></body>
    </html>
    """

    func testCompleteDocument() {
        let reply = "Je crée ton compteur.\n\n```html\n\(document)\n```\n\nC'est prêt ! Tu peux demander un thème sombre."
        let parsed = ResponseParser.parse(reply)
        XCTAssertEqual(parsed.html, document + "\n")
        XCTAssertTrue(parsed.htmlIsComplete)
        XCTAssertFalse(parsed.isWritingCode)
        XCTAssertEqual(parsed.prose, "Je crée ton compteur.\n\nC'est prêt ! Tu peux demander un thème sombre.")
        XCTAssertTrue(parsed.edits.isEmpty)
        XCTAssertEqual(parsed.codeLineCount, 5)
    }

    func testStreamingPrefixesNeverCrashAndConverge() {
        let reply = "Voici.\n\n```html\n\(document)\n```\n\nFini."
        var sawWriting = false
        for end in reply.indices {
            let parsed = ResponseParser.parse(String(reply[..<end]))
            if parsed.isWritingCode { sawWriting = true }
            if let html = parsed.html {
                XCTAssertFalse(html.contains("```\n\nFini"))
                let lastLine = html.split(separator: "\n").last.map(String.init) ?? ""
                XCTAssertFalse(!lastLine.isEmpty && lastLine.allSatisfy { $0 == "`" }, "partial fence leaked: \(html.suffix(12))")
            }
        }
        XCTAssertTrue(sawWriting)
        let final = ResponseParser.parse(reply)
        XCTAssertEqual(final.html, document + "\n")
        XCTAssertEqual(final.prose, "Voici.\n\nFini.")
    }

    func testFenceLineInsideDocumentIsKept() {
        let tricky = "<!DOCTYPE html>\n<html>\n<body>\n<pre>\n```\ncode\n```\n</pre>\n</body>\n</html>"
        let parsed = ResponseParser.parse("Go.\n```html\n\(tricky)\n```\nFin.")
        XCTAssertEqual(parsed.html, tricky + "\n")
        XCTAssertEqual(parsed.prose, "Go.\nFin.")
    }

    func testTruncatedDocument() {
        let parsed = ResponseParser.parse("Début\n```html\n<!DOCTYPE html>\n<html>\n<body>\n<div>")
        XCTAssertEqual(parsed.html, "<!DOCTYPE html>\n<html>\n<body>\n<div>\n")
        XCTAssertFalse(parsed.htmlIsComplete)
        XCTAssertTrue(parsed.isWritingCode)
    }

    func testUnfencedDocument() {
        let parsed = ResponseParser.parse("Voilà :\n\(document)\nBonne utilisation.")
        XCTAssertEqual(parsed.html, document + "\n")
        XCTAssertTrue(parsed.htmlIsComplete)
        XCTAssertEqual(parsed.prose, "Voilà :\n\nBonne utilisation.")
    }

    func testUnlabelledFenceWithDocument() {
        let parsed = ResponseParser.parse("Ok\n```\n\(document)\n```")
        XCTAssertEqual(parsed.html, document + "\n")
    }

    func testEdits() {
        let reply = """
        Je passe le bouton en bleu.

        ```edit
        <<<<<<< SEARCH
          color: red;
        =======
          color: blue;
        >>>>>>> REPLACE
        <<<<<<< SEARCH
        <h1>Ancien</h1>
        =======
        >>>>>>> REPLACE
        ```

        Terminé.
        """
        let parsed = ResponseParser.parse(reply)
        XCTAssertNil(parsed.html)
        XCTAssertEqual(parsed.edits, [
            SearchReplaceEdit(search: "  color: red;", replace: "  color: blue;"),
            SearchReplaceEdit(search: "<h1>Ancien</h1>", replace: ""),
        ])
        XCTAssertEqual(parsed.prose, "Je passe le bouton en bleu.\n\nTerminé.")
        XCTAssertFalse(parsed.isWritingCode)
    }

    func testPartialAndUnfencedEdits() {
        let partial = ResponseParser.parse("Ok\n```edit\n<<<<<<< SEARCH\na\n=======\nb\n>>>>>>> REPLACE\n<<<<<<< SEARCH\nc\n====")
        XCTAssertEqual(partial.edits.count, 1)
        XCTAssertTrue(partial.isWritingCode)

        let unfenced = ResponseParser.parse("Ok\n<<<<<<< SEARCH\na\n=======\nb\n>>>>>>> REPLACE\nFin")
        XCTAssertEqual(unfenced.edits, [SearchReplaceEdit(search: "a", replace: "b")])
        XCTAssertEqual(unfenced.prose, "Ok\nFin")
    }

    func testPlainAnswerAndSnippet() {
        let plain = ResponseParser.parse("Oui, c'est possible.\n\n```js\nconsole.log(1)\n```\nVoilà.")
        XCTAssertNil(plain.html)
        XCTAssertTrue(plain.edits.isEmpty)
        XCTAssertTrue(plain.prose.contains("console.log(1)"))

        let snippet = ResponseParser.parse("Exemple :\n```html\n<button>OK</button>\n<p>a</p>\n<p>b</p>\n<p>c</p>\n```\nFin")
        XCTAssertNil(snippet.html)
        XCTAssertTrue(snippet.prose.contains("<button>OK</button>"))
    }

    func testCRLF() {
        let parsed = ResponseParser.parse("Hi\r\n```html\r\n<!DOCTYPE html>\r\n<html></html>\r\n```\r\n")
        XCTAssertEqual(parsed.html, "<!DOCTYPE html>\n<html></html>\n")
    }
}

final class EditApplierTests: XCTestCase {
    let html = "<html>\n  <style>\n    .btn {\n      color: red;\n    }\n  </style>\n  <h1>Titre</h1>\n</html>\n"

    func testExact() {
        let outcome = EditApplier.apply([SearchReplaceEdit(search: "      color: red;", replace: "      color: blue;")], to: html)
        XCTAssertTrue(outcome.succeeded)
        XCTAssertTrue(outcome.html.contains("color: blue;"))
        XCTAssertFalse(outcome.html.contains("color: red;"))
    }

    func testIndentationInsensitiveKeepsIndent() {
        let edit = SearchReplaceEdit(search: ".btn {\n  color: red;\n}", replace: ".btn {\n  color: green;\n  font-weight: 700;\n}")
        let outcome = EditApplier.apply([edit], to: html)
        XCTAssertTrue(outcome.succeeded)
        XCTAssertTrue(outcome.html.contains("    .btn {\n      color: green;\n      font-weight: 700;\n    }\n"), outcome.html)
    }

    func testSequentialDeleteAndFailure() {
        let edits = [
            SearchReplaceEdit(search: "  <h1>Titre</h1>\n", replace: ""),
            SearchReplaceEdit(search: "introuvable", replace: "x"),
            SearchReplaceEdit(search: "", replace: "x"),
        ]
        let outcome = EditApplier.apply(edits, to: html)
        XCTAssertEqual(outcome.appliedCount, 1)
        XCTAssertEqual(outcome.failed.count, 2)
        XCTAssertFalse(outcome.succeeded)
        XCTAssertFalse(outcome.html.contains("<h1>"))
    }

    func testFuzzyDeleteRemovesLines() {
        let outcome = EditApplier.apply([SearchReplaceEdit(search: "<h1>Titre</h1>   ", replace: "")], to: html)
        XCTAssertTrue(outcome.succeeded)
        XCTAssertEqual(outcome.html, "<html>\n  <style>\n    .btn {\n      color: red;\n    }\n  </style>\n</html>\n")
    }
}

final class HTMLMetaTests: XCTestCase {
    func testExtract() {
        let html = """
        <!DOCTYPE html><html><head>
        <meta charset="utf-8">
        <title> Mon &amp; App </title>
        <meta content="🚀✨" name="app-emoji">
        <meta name='theme-color' content='#3af'>
        <meta name="description" content="Une app de test">
        </head></html>
        """
        let meta = HTMLMeta.extract(from: html)
        XCTAssertEqual(meta.title, "Mon & App")
        XCTAssertEqual(meta.emoji, "🚀")
        XCTAssertEqual(meta.themeColor, "#33AAFF")
        XCTAssertEqual(meta.description, "Une app de test")
    }

    func testMissingAndInvalid() {
        let meta = HTMLMeta.extract(from: "<html><head><meta name=\"app-emoji\" content=\"A\"><meta name=\"theme-color\" content=\"red\"></head></html>")
        XCTAssertNil(meta.title)
        XCTAssertNil(meta.emoji)
        XCTAssertNil(meta.themeColor)
        XCTAssertEqual(HTMLMeta.normalizeHex("#a1B2c3"), "#A1B2C3")
        XCTAssertNil(HTMLMeta.normalizeHex("#12345"))
    }
}

final class ConversationBuilderTests: XCTestCase {
    func testNewAppConversation() {
        let wire = ConversationBuilder.build(history: [], request: " Un minuteur ", currentHTML: nil, versionNumber: nil)
        XCTAssertEqual(wire.count, 1)
        XCTAssertEqual(wire[0].role, .user)
        XCTAssertTrue(wire[0].text.contains("<demande>\nUn minuteur\n</demande>"))
        XCTAssertFalse(wire[0].text.contains("application_actuelle"))
    }

    func testHistoryIsAlternatingAndCarriesCurrentApp() {
        let version = UUID()
        let history = [
            ChatMessage(role: .assistant, text: "orphelin"),
            ChatMessage(role: .user, text: "Crée un minuteur"),
            ChatMessage(role: .assistant, text: "Voici ton minuteur.", versionID: version),
            ChatMessage(role: .assistant, text: "Erreur réseau", kind: .error),
            ChatMessage(role: .user, text: "Ajoute un son"),
        ]
        let wire = ConversationBuilder.build(history: history, request: "Et un mode sombre", imageJPEGBase64: "QUJD",
                                             currentHTML: "<html>v1</html>", versionNumber: 1)
        XCTAssertEqual(wire.map(\.role), [.user, .assistant, .user])
        XCTAssertTrue(wire[1].text.contains(Prompts.deliveredStub))
        XCTAssertFalse(wire.contains { $0.text.contains("Erreur réseau") })
        XCTAssertTrue(wire[2].text.hasPrefix("Ajoute un son\n\n<application_actuelle version=\"1\">\n<html>v1</html>"))
        XCTAssertTrue(wire[2].text.contains("Et un mode sombre"))
        XCTAssertEqual(wire[2].imageJPEGBase64, "QUJD")
    }

    func testHistoryIsBounded() {
        var history: [ChatMessage] = []
        for index in 0..<40 {
            history.append(ChatMessage(role: index % 2 == 0 ? .user : .assistant, text: "m\(index)"))
        }
        let wire = ConversationBuilder.build(history: history, request: "suite", currentHTML: nil, versionNumber: nil, maxHistory: 6)
        XCTAssertEqual(wire.count, 7)
        XCTAssertEqual(wire.first?.role, .user)
        XCTAssertEqual(wire.last?.role, .user)
    }

    func testSystemPromptMentionsContract() {
        XCTAssertTrue(Prompts.system.contains("```html"))
        XCTAssertTrue(Prompts.system.contains("<<<<<<< SEARCH"))
        XCTAssertTrue(Prompts.system.contains("app-emoji"))
        XCTAssertFalse(Prompts.system.hasPrefix(" "))
    }
}

/// Runs the demo script through the same steps as the app's generation engine.
final class DemoFlowTests: XCTestCase {
    private func bundledDemoApp() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App/Resources/DemoApp.html")
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testCreateThenEditThenRepair() throws {
        let demo = try bundledDemoApp()

        // 1. Creation: the streamed reply converges to the bundled document.
        let first = ConversationBuilder.build(history: [], request: "Un minuteur", currentHTML: nil, versionNumber: nil)
        let creation = DemoScript.reply(for: first.last!.text, demoHTML: demo)
        var received = ""
        var sawCode = false
        for chunk in stride(from: 0, to: creation.count, by: 257) {
            let start = creation.index(creation.startIndex, offsetBy: chunk)
            let end = creation.index(start, offsetBy: 257, limitedBy: creation.endIndex) ?? creation.endIndex
            received += creation[start..<end]
            let live = ResponseParser.parse(received)
            if live.isWritingCode { sawCode = true }
            XCTAssertTrue(live.edits.isEmpty)
        }
        XCTAssertTrue(sawCode)
        let created = ResponseParser.parse(received)
        XCTAssertTrue(created.htmlIsComplete)
        let v1 = try XCTUnwrap(created.html)
        XCTAssertEqual(v1, demo.trimmingCharacters(in: .whitespacesAndNewlines) + "\n")
        XCTAssertTrue(created.prose.hasPrefix("Mode démo"))
        XCTAssertFalse(created.prose.contains("<!DOCTYPE"))

        let meta = HTMLMeta.extract(from: v1)
        XCTAssertEqual(meta.title, "Focus")
        XCTAssertEqual(meta.emoji, "🍅")
        XCTAssertEqual(meta.themeColor, "#FF6B35")
        XCTAssertNotNil(meta.description)

        // 2. Modification: a targeted edit that applies cleanly, several times in a row.
        var current = v1
        for expected in ["#3B82F6", "#10B981"] {
            let wire = ConversationBuilder.build(history: [], request: "Change la couleur", currentHTML: current, versionNumber: 1)
            let edit = ResponseParser.parse(DemoScript.reply(for: wire.last!.text, demoHTML: demo))
            XCTAssertNil(edit.html)
            XCTAssertEqual(edit.edits.count, 2)
            let outcome = EditApplier.apply(edit.edits, to: current)
            XCTAssertTrue(outcome.succeeded, "failed: \(outcome.failed)")
            XCTAssertEqual(HTMLMeta.extract(from: outcome.html).themeColor, expected)
            XCTAssertTrue(outcome.html.contains("--accent: \(expected);"))
            XCTAssertEqual(outcome.html.components(separatedBy: "\n").count, current.components(separatedBy: "\n").count)
            current = outcome.html
        }

        // 3. Repair: asked for the whole document, the script sends form A.
        let repair = DemoScript.reply(for: "<application_actuelle>x</application_actuelle>\n" + Prompts.repair(failedCount: 1, totalCount: 2), demoHTML: demo)
        XCTAssertTrue(ResponseParser.parse(repair).htmlIsComplete)
    }
}
