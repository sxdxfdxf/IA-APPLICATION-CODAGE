import Foundation

/// Identity of a generated app, read from its own `<head>`.
struct HTMLMeta: Equatable {
    var title: String? = nil
    var emoji: String? = nil
    var themeColor: String? = nil
    var description: String? = nil

    static func extract(from html: String) -> HTMLMeta {
        var meta = HTMLMeta()
        // Only the head matters; cap the scan for very large documents.
        let head = String(html.prefix(20_000))

        if let title = firstCapture(#"<title[^>]*>(.*?)</title>"#, in: head) {
            let cleaned = decodeEntities(title).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty { meta.title = String(cleaned.prefix(40)) }
        }
        if let emoji = metaContent(named: "app-emoji", in: head),
           let first = emoji.trimmingCharacters(in: .whitespacesAndNewlines).first,
           !first.isASCII {
            meta.emoji = String(first)
        }
        if let color = metaContent(named: "theme-color", in: head) {
            meta.themeColor = normalizeHex(color)
        }
        if let description = metaContent(named: "description", in: head) {
            let cleaned = decodeEntities(description).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty { meta.description = String(cleaned.prefix(200)) }
        }
        return meta
    }

    private static func metaContent(named name: String, in html: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        guard let tag = firstMatch(#"<meta\b[^>]*\bname\s*=\s*["']"# + escaped + #"["'][^>]*>"#, in: html) else {
            return nil
        }
        return firstCapture(#"\bcontent\s*=\s*"([^"]*)""#, in: tag)
            ?? firstCapture(#"\bcontent\s*=\s*'([^']*)'"#, in: tag)
    }

    static func normalizeHex(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.hasPrefix("#") else { return nil }
        value.removeFirst()
        let hexDigits = Set("0123456789abcdefABCDEF")
        guard value.allSatisfy({ hexDigits.contains($0) }) else { return nil }
        if value.count == 3 {
            value = value.map { "\($0)\($0)" }.joined()
        }
        if value.count == 8 { value = String(value.prefix(6)) }
        guard value.count == 6 else { return nil }
        return "#" + value.uppercased()
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range, in: text) else { return nil }
        return String(text[swiftRange])
    }

    private static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1,
              let swiftRange = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[swiftRange])
    }

    private static func decodeEntities(_ text: String) -> String {
        var result = text
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " "]
        for (entity, value) in entities {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        return result
    }
}
