import Foundation

struct EditOutcome: Equatable {
    var html: String
    var appliedCount: Int
    var failed: [SearchReplaceEdit]

    var succeeded: Bool { failed.isEmpty && appliedCount > 0 }
}

/// Applies SEARCH/REPLACE edits to a document, in order.
enum EditApplier {
    static func apply(_ edits: [SearchReplaceEdit], to original: String) -> EditOutcome {
        var html = original.replacingOccurrences(of: "\r\n", with: "\n")
        var applied = 0
        var failed: [SearchReplaceEdit] = []

        for edit in edits {
            let search = edit.search.replacingOccurrences(of: "\r\n", with: "\n")
            let replace = edit.replace.replacingOccurrences(of: "\r\n", with: "\n")
            if let updated = applyOne(search: search, replace: replace, to: html) {
                html = updated
                applied += 1
            } else {
                failed.append(edit)
            }
        }
        return EditOutcome(html: html, appliedCount: applied, failed: failed)
    }

    private static func applyOne(search: String, replace: String, to html: String) -> String? {
        guard !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        // 1. Exact match.
        if let range = html.range(of: search) {
            return html.replacingCharacters(in: range, with: replace)
        }

        // 2. Same text ignoring surrounding blank lines.
        let stripped = search.trimmingCharacters(in: .newlines)
        if stripped != search, let range = html.range(of: stripped) {
            return html.replacingCharacters(in: range, with: replace.trimmingCharacters(in: .newlines))
        }

        // 3. Line by line, ignoring indentation and trailing spaces.
        let htmlLines = html.components(separatedBy: "\n")
        var needle = search.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        while let first = needle.first, first.isEmpty { needle.removeFirst() }
        while let last = needle.last, last.isEmpty { needle.removeLast() }
        guard !needle.isEmpty, needle.count <= htmlLines.count else { return nil }

        let haystack = htmlLines.map { $0.trimmingCharacters(in: .whitespaces) }
        var matchStart: Int? = nil
        for start in 0...(haystack.count - needle.count) where haystack[start] == needle[0] {
            var matches = true
            for offset in 1..<needle.count where haystack[start + offset] != needle[offset] {
                matches = false
                break
            }
            if matches {
                matchStart = start
                break
            }
        }
        guard let start = matchStart else { return nil }

        var result = Array(htmlLines[..<start])
        let replacement = replace.trimmingCharacters(in: .newlines)
        if !replacement.isEmpty {
            result.append(contentsOf: reindent(replacement, like: htmlLines[start], searchFirstLine: search))
        }
        result.append(contentsOf: htmlLines[(start + needle.count)...])
        return result.joined(separator: "\n")
    }

    /// When the match ignored indentation, shift the replacement by the same
    /// amount so the edited region keeps the document's indentation.
    private static func reindent(_ replacement: String, like documentLine: String, searchFirstLine search: String) -> [String] {
        let lines = replacement.components(separatedBy: "\n")
        let searchFirst = search.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        let documentIndent = String(documentLine.prefix { $0 == " " || $0 == "\t" })
        let searchIndent = String(searchFirst.prefix { $0 == " " || $0 == "\t" })
        guard documentIndent != searchIndent, documentIndent.hasPrefix(searchIndent) else { return lines }
        let extra = String(documentIndent.dropFirst(searchIndent.count))
        return lines.map { $0.trimmingCharacters(in: .whitespaces).isEmpty ? $0 : extra + $0 }
    }
}
