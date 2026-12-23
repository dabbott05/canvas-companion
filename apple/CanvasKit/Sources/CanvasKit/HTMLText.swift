import Foundation

// Turns the HTML that instructors write in Canvas into plain text, for snippets and the
// syllabus check. Ported from src/main/html.ts. It matches unicode scalars, not grapheme
// clusters, so it treats text the way the JavaScript version does. `RichText` keeps the
// formatting, for whole pages.

private let namedEntities: [String: String] = [
    "amp": "&",
    "lt": "<",
    "gt": ">",
    "quot": "\"",
    "apos": "'",
    "nbsp": " ",
    "rsquo": "\u{2019}",
    "lsquo": "\u{2018}",
    "rdquo": "\u{201D}",
    "ldquo": "\u{201C}",
    "ndash": "\u{2013}",
    "mdash": "\u{2014}",
    "hellip": "\u{2026}"
]

/// The text of an HTML fragment: scripts and styles removed, tags dropped, entities decoded,
/// and runs of whitespace collapsed to one space.
public func stripHTML(_ html: String?) -> String {
    guard let html, !html.isEmpty else { return "" }
    var text = html
    text.replace(/<(script|style)[\s\S]*?<\/\1>/.ignoresCase().matchingSemantics(.unicodeScalar), with: " ")
    text.replace(/<br\s*\/?>|<\/(?:p|div|li|h\d)>/.ignoresCase().matchingSemantics(.unicodeScalar), with: " ")
    text.replace(/<[^>]+>/.matchingSemantics(.unicodeScalar), with: "")
    decodeEntities(&text)
    text.replace(/\s+/.matchingSemantics(.unicodeScalar), with: " ")
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Decodes "&amp;", "&#39;", "&#x2019;" and the named entities above, leaving others as written.
private func decodeEntities(_ text: inout String) {
    text.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/.ignoresCase().matchingSemantics(.unicodeScalar)) { match in
        decodeEntity(String(match.output.1)) ?? String(match.output.0)
    }
}

/// "#39", "#x2019" or "rsquo" → the character, or nil to leave the entity as written.
private func decodeEntity(_ code: String) -> String? {
    guard code.hasPrefix("#") else { return namedEntities[code.lowercased()] }
    let digits = code.dropFirst()
    let value = digits.first?.lowercased() == "x" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
    return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
}

/// Shortens text to at most `max` characters plus "…", breaking at a space when one is near the end.
public func truncate(_ text: String, to max: Int) -> String {
    guard text.count > max else { return text }
    var cut = String(text.prefix(max))
    if let lastSpace = cut.lastIndex(of: " "),
       Double(cut.distance(from: cut.startIndex, to: lastSpace)) > Double(max) * 0.6 {
        cut = String(cut[..<lastSpace])
    }
    while let last = cut.last, last.isWhitespace { cut.removeLast() }
    return cut + "…"
}
