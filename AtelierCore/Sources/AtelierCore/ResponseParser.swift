import Foundation

struct SearchReplaceEdit: Equatable {
    var search: String
    var replace: String
}

/// What an assistant reply contains, as far as it has been received.
struct ParsedResponse: Equatable {
    /// Text meant for the user (everything outside the app code).
    var prose: String = ""
    /// Full HTML document, possibly truncated while the reply is still streaming.
    var html: String? = nil
    var htmlIsComplete: Bool = false
    /// Completed search/replace edits, in order.
    var edits: [SearchReplaceEdit] = []
    /// True while a code block is open at the end of the received text.
    var isWritingCode: Bool = false
    var codeLineCount: Int = 0
    /// The last lines of code received, for the live build display.
    var codeTail: [String] = []
}

/// Parses assistant replies that follow the Atelier output contract:
/// a ```html fenced document, or ```edit fenced SEARCH/REPLACE blocks.
/// The parser is stateless and tolerant: it is re-run on the growing text
/// while streaming, and it accepts replies that forget a fence.
enum ResponseParser {
    private static let tailSize = 8

    static func parse(_ raw: String) -> ParsedResponse {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = text.components(separatedBy: "\n")
        let lastHTMLCloseLine = lines.lastIndex { containsHTMLClose($0) }

        var result = ParsedResponse()
        var prose: [String] = []
        var documents: [(body: [String], complete: Bool)] = []
        var codeLines: [String] = []
        var index = 0

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // SEARCH/REPLACE markers written without a fence.
            if isEditStart(trimmed) {
                let parsed = parseEdit(lines, from: index)
                codeLines.append(contentsOf: lines[index..<parsed.next])
                if let edit = parsed.edit {
                    result.edits.append(edit)
                } else {
                    result.isWritingCode = true
                }
                index = parsed.next
                continue
            }

            guard trimmed.hasPrefix("```") else {
                prose.append(line)
                index += 1
                continue
            }

            let info = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased()
            switch classify(info: info, lines: lines, after: index) {
            case .html:
                var body: [String] = []
                var cursor = index + 1
                var closed = false
                var sawClose = false
                while cursor < lines.count {
                    let current = lines[cursor]
                    if current.trimmingCharacters(in: .whitespaces) == "```" {
                        let moreHTMLAhead = (lastHTMLCloseLine ?? -1) > cursor
                        if sawClose || !moreHTMLAhead {
                            closed = true
                            break
                        }
                    }
                    if containsHTMLClose(current) { sawClose = true }
                    body.append(current)
                    cursor += 1
                }
                if !closed, let last = body.last {
                    // A fence that is still arriving ("`" or "``").
                    let tail = last.trimmingCharacters(in: .whitespaces)
                    if !tail.isEmpty, tail.count < 3, tail.allSatisfy({ $0 == "`" }) {
                        body.removeLast()
                    }
                }
                let joined = body.joined(separator: "\n").lowercased()
                let looksLikeDocument = joined.contains("<html") || joined.contains("<!doctype")
                    || (!closed && body.count < 4)
                if looksLikeDocument {
                    documents.append((body, closed || sawClose))
                    codeLines.append(contentsOf: body)
                    if !closed { result.isWritingCode = true }
                } else {
                    // An illustrative snippet, not the app: keep it readable in the prose.
                    prose.append(line)
                    prose.append(contentsOf: body)
                    if closed { prose.append("```") }
                }
                index = closed ? cursor + 1 : cursor

            case .edit:
                var cursor = index + 1
                var closed = false
                while cursor < lines.count {
                    let current = lines[cursor].trimmingCharacters(in: .whitespaces)
                    if current == "```" {
                        closed = true
                        break
                    }
                    if isEditStart(current) {
                        let parsed = parseEdit(lines, from: cursor)
                        codeLines.append(contentsOf: lines[cursor..<parsed.next])
                        if let edit = parsed.edit {
                            result.edits.append(edit)
                        }
                        cursor = parsed.next
                    } else {
                        cursor += 1
                    }
                }
                if !closed { result.isWritingCode = true }
                index = closed ? cursor + 1 : cursor

            case .other:
                prose.append(line)
                var cursor = index + 1
                while cursor < lines.count {
                    let current = lines[cursor]
                    prose.append(current)
                    cursor += 1
                    if current.trimmingCharacters(in: .whitespaces) == "```" { break }
                }
                index = cursor
            }
        }

        if let document = documents.last(where: { $0.complete }) ?? documents.last {
            result.html = finalize(document.body.joined(separator: "\n"), complete: document.complete)
            result.htmlIsComplete = document.complete
        } else if result.edits.isEmpty, !result.isWritingCode,
                  let unfenced = extractUnfencedDocument(text) {
            result.html = finalize(unfenced.html, complete: unfenced.complete)
            result.htmlIsComplete = unfenced.complete
            result.isWritingCode = !unfenced.complete
            prose = unfenced.prose.components(separatedBy: "\n")
            codeLines = unfenced.html.components(separatedBy: "\n")
        }

        result.prose = cleanProse(prose)
        result.codeLineCount = codeLines.count
        result.codeTail = Array(codeLines.suffix(tailSize))
        return result
    }

    // MARK: - Helpers

    private enum BlockKind { case html, edit, other }

    private static func classify(info: String, lines: [String], after index: Int) -> BlockKind {
        if ["html", "htm", "html5", "xhtml"].contains(info) { return .html }
        if ["edit", "edits", "diff", "patch", "search-replace"].contains(info) { return .edit }
        // Unlabelled or unexpected label: look at the first meaningful line.
        var cursor = index + 1
        while cursor < lines.count {
            let candidate = lines[cursor].trimmingCharacters(in: .whitespaces)
            if candidate.isEmpty {
                cursor += 1
                continue
            }
            let lower = candidate.lowercased()
            if lower.hasPrefix("<!doctype") || lower.hasPrefix("<html") { return .html }
            if isEditStart(candidate) { return .edit }
            return .other
        }
        return .other
    }

    private static func containsHTMLClose(_ line: String) -> Bool {
        line.range(of: "</html>", options: .caseInsensitive) != nil
    }

    static func isEditStart(_ trimmed: String) -> Bool {
        trimmed.hasPrefix("<<<<<<<") || (trimmed.hasPrefix("<<<<<") && trimmed.uppercased().contains("SEARCH"))
    }

    private static func isDivider(_ trimmed: String) -> Bool {
        trimmed.count >= 5 && trimmed.allSatisfy { $0 == "=" }
    }

    private static func isEditEnd(_ trimmed: String) -> Bool {
        trimmed.hasPrefix(">>>>>")
    }

    /// Parses one SEARCH/REPLACE block starting at the `<<<<<<<` line.
    /// Returns a nil edit when the block is still incomplete.
    private static func parseEdit(_ lines: [String], from start: Int) -> (next: Int, edit: SearchReplaceEdit?) {
        var search: [String] = []
        var replace: [String] = []
        var inReplace = false
        var cursor = start + 1
        while cursor < lines.count {
            let trimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
            if !inReplace, isDivider(trimmed) {
                inReplace = true
            } else if inReplace, isEditEnd(trimmed) {
                let edit = SearchReplaceEdit(search: search.joined(separator: "\n"),
                                             replace: replace.joined(separator: "\n"))
                return (cursor + 1, edit)
            } else if inReplace {
                replace.append(lines[cursor])
            } else {
                search.append(lines[cursor])
            }
            cursor += 1
        }
        return (lines.count, nil)
    }

    private static func finalize(_ html: String, complete: Bool) -> String {
        var document = html.trimmingCharacters(in: .whitespacesAndNewlines)
        if complete, let close = document.range(of: "</html>", options: [.caseInsensitive, .backwards]) {
            document = String(document[..<close.upperBound])
        }
        return document + "\n"
    }

    private static func extractUnfencedDocument(_ text: String) -> (html: String, complete: Bool, prose: String)? {
        guard let start = text.range(of: "<!doctype html", options: .caseInsensitive) else { return nil }
        let before = String(text[..<start.lowerBound])
        if let close = text.range(of: "</html>", options: [.caseInsensitive, .backwards]),
           close.lowerBound >= start.upperBound {
            let html = String(text[start.lowerBound..<close.upperBound])
            let after = String(text[close.upperBound...])
            return (html, true, before + "\n" + after)
        }
        return (String(text[start.lowerBound...]), false, before)
    }

    private static func cleanProse(_ lines: [String]) -> String {
        var output: [String] = []
        var blankRun = 0
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                blankRun += 1
                if blankRun > 1 { continue }
            } else {
                blankRun = 0
            }
            output.append(line)
        }
        return output.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
