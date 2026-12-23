import Foundation

// A small, forgiving HTML parser for the text instructors write in Canvas. It only turns the
// HTML into a tree of elements and text; it never runs or loads anything. `RichText` then keeps
// the parts the app knows how to show.
//
// It follows the HTML rules that matter for Canvas's editor output: void elements, paragraphs
// and list items that close themselves, table cells and rows, raw text in <script> and <style>,
// comments, and entities. Anything it doesn't understand is kept as plain nesting or skipped.

/// An element or a run of text in parsed HTML.
enum HTMLNode: Equatable, Sendable {
    case element(HTMLElement)
    case text(String)
}

/// One element, with its attribute names in lowercase.
struct HTMLElement: Equatable, Sendable {
    var name: String
    var attributes: [String: String] = [:]
    var children: [HTMLNode] = []

    subscript(attribute: String) -> String? { attributes[attribute] }
}

enum HTMLParser {
    /// How deep elements nest before deeper ones are flattened into their parent, so a page
    /// built to nest thousands of levels can't exhaust the stack later.
    static let maxDepth = 64

    /// The children of the document: the fragment's top-level elements and text.
    static func parse(_ html: String) -> [HTMLNode] {
        var builder = TreeBuilder()
        var tokenizer = Tokenizer(Array(html.utf8))
        while let token = tokenizer.next() {
            builder.take(token)
        }
        return builder.finish()
    }
}

// MARK: - Tokens

private enum Token {
    case start(name: String, attributes: [String: String])
    case end(name: String)
    case text(String)
}

/// Elements that never have children.
private let voidElements: Set<String> = [
    "area", "base", "br", "col", "embed", "hr", "img", "input", "keygen", "link", "meta", "param", "source", "track", "wbr"
]

/// Elements whose content isn't HTML. The tokenizer skips to their end tag without reading it.
private let rawTextElements: Set<String> = [
    "script", "style", "textarea", "title", "xmp", "iframe", "noembed", "noframes", "noscript", "plaintext"
]

private struct Tokenizer {
    private let bytes: [UInt8]
    private var index = 0
    /// Set after a raw text element's start tag: its end tag comes next.
    private var pendingEnd: String?

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func next() -> Token? {
        while true {
            if let name = pendingEnd {
                pendingEnd = nil
                skipRawText(until: name)
                return .end(name: name)
            }
            guard index < bytes.count else { return nil }
            guard bytes[index] == UInt8(ascii: "<"), startsMarkup(at: index) else { return text() }
            if let token = markup() { return token }
            // A comment or declaration: nothing to hand on, so read on.
        }
    }

    /// Text up to the next thing that starts a tag.
    private mutating func text() -> Token {
        let start = index
        index += 1 // a "<" that doesn't start a tag is text
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "<"), startsMarkup(at: index) { break }
            index += 1
        }
        return .text(decodeHTMLEntities(string(start, index)))
    }

    private func startsMarkup(at position: Int) -> Bool {
        guard position + 1 < bytes.count else { return false }
        let next = bytes[position + 1]
        return isLetter(next) || next == UInt8(ascii: "/") || next == UInt8(ascii: "!") || next == UInt8(ascii: "?")
    }

    /// The tag at `index`, or nil after skipping a comment or declaration there.
    private mutating func markup() -> Token? {
        let second = bytes[index + 1]
        if second == UInt8(ascii: "!") {
            if matches("<!--", at: index) {
                skip(past: Array("-->".utf8), from: index + 4)
            } else if matches("<![CDATA[", at: index) {
                let start = index + 9
                let end = find(Array("]]>".utf8), from: start) ?? bytes.count
                index = min(end + 3, bytes.count)
                return .text(string(start, end))
            } else {
                skip(past: [UInt8(ascii: ">")], from: index + 2)
            }
            return nil
        }
        if second == UInt8(ascii: "?") {
            skip(past: [UInt8(ascii: ">")], from: index + 2)
            return nil
        }
        if second == UInt8(ascii: "/") {
            guard index + 2 < bytes.count, isLetter(bytes[index + 2]) else {
                // "</>" or "</ x>": not a tag, so skipped like a comment.
                skip(past: [UInt8(ascii: ">")], from: index + 2)
                return nil
            }
            index += 2
            let name = readName()
            skip(past: [UInt8(ascii: ">")], from: index)
            return .end(name: name)
        }
        index += 1
        let name = readName()
        let attributes = readAttributes()
        if rawTextElements.contains(name) { pendingEnd = name }
        return .start(name: name, attributes: attributes)
    }

    private mutating func readName() -> String {
        let start = index
        while index < bytes.count, !isSpace(bytes[index]), bytes[index] != UInt8(ascii: ">"), bytes[index] != UInt8(ascii: "/") {
            index += 1
        }
        return string(start, index).lowercased()
    }

    /// Attributes up to and including the tag's ">". The first of a repeated name wins, as in browsers.
    private mutating func readAttributes() -> [String: String] {
        var attributes: [String: String] = [:]
        while index < bytes.count {
            while index < bytes.count, isSpace(bytes[index]) || bytes[index] == UInt8(ascii: "/") { index += 1 }
            guard index < bytes.count else { break }
            if bytes[index] == UInt8(ascii: ">") {
                index += 1
                break
            }
            let nameStart = index
            index += 1 // a name can start with "=" or a quote
            while index < bytes.count, !isSpace(bytes[index]), ![UInt8(ascii: "="), UInt8(ascii: ">"), UInt8(ascii: "/")].contains(bytes[index]) {
                index += 1
            }
            let name = string(nameStart, index).lowercased()
            while index < bytes.count, isSpace(bytes[index]) { index += 1 }
            var value = ""
            if index < bytes.count, bytes[index] == UInt8(ascii: "=") {
                index += 1
                while index < bytes.count, isSpace(bytes[index]) { index += 1 }
                value = readValue()
            }
            if attributes[name] == nil { attributes[name] = value }
        }
        return attributes
    }

    private mutating func readValue() -> String {
        guard index < bytes.count else { return "" }
        let quote = bytes[index]
        if quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") {
            let start = index + 1
            let end = bytes[start...].firstIndex(of: quote) ?? bytes.count
            index = min(end + 1, bytes.count)
            return decodeHTMLEntities(string(start, end))
        }
        let start = index
        while index < bytes.count, !isSpace(bytes[index]), bytes[index] != UInt8(ascii: ">") { index += 1 }
        return decodeHTMLEntities(string(start, index))
    }

    /// Moves past the end tag `</name` (any case), or to the end when there isn't one.
    private mutating func skipRawText(until name: String) {
        let closing = Array("</\(name)".utf8)
        var position = index
        while position < bytes.count {
            if bytes[position] == UInt8(ascii: "<"), matchesIgnoringCase(closing, at: position) {
                let after = position + closing.count
                if after >= bytes.count || isSpace(bytes[after]) || bytes[after] == UInt8(ascii: ">") || bytes[after] == UInt8(ascii: "/") {
                    skip(past: [UInt8(ascii: ">")], from: after)
                    return
                }
            }
            position += 1
        }
        index = bytes.count
    }

    private mutating func skip(past marker: [UInt8], from position: Int) {
        index = find(marker, from: position).map { $0 + marker.count } ?? bytes.count
    }

    private func find(_ marker: [UInt8], from position: Int) -> Int? {
        guard !marker.isEmpty, position < bytes.count else { return nil }
        var i = position
        while i + marker.count <= bytes.count {
            if bytes[i] == marker[0], Array(bytes[i ..< i + marker.count]) == marker { return i }
            i += 1
        }
        return nil
    }

    private func matches(_ text: String, at position: Int) -> Bool {
        matchesIgnoringCase(Array(text.utf8), at: position)
    }

    private func matchesIgnoringCase(_ marker: [UInt8], at position: Int) -> Bool {
        guard position + marker.count <= bytes.count else { return false }
        for (offset, byte) in marker.enumerated() where lower(bytes[position + offset]) != lower(byte) {
            return false
        }
        return true
    }

    private func string(_ start: Int, _ end: Int) -> String {
        guard start < end else { return "" }
        return String(decoding: bytes[start ..< end], as: UTF8.self)
    }
}

private func isLetter(_ byte: UInt8) -> Bool {
    (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte | 0x20)
}

private func isSpace(_ byte: UInt8) -> Bool {
    byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0C || byte == 0x0D
}

private func lower(_ byte: UInt8) -> UInt8 {
    isLetter(byte) ? byte | 0x20 : byte
}

// MARK: - Tree

/// Elements that end an open paragraph when they start.
private let closesParagraph: Set<String> = [
    "address", "article", "aside", "blockquote", "details", "dialog", "div", "dl", "fieldset", "figcaption", "figure",
    "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hgroup", "hr", "li", "main", "menu", "nav", "ol",
    "p", "pre", "section", "table", "ul", "dd", "dt"
]

/// Where a search for an open element to close stops, as HTML's "scope".
private let scopeBoundaries: Set<String> = ["table", "td", "th", "caption", "button", "object", "template", "html"]

private let headings: Set<String> = ["h1", "h2", "h3", "h4", "h5", "h6"]

private struct TreeBuilder {
    /// The open elements. The first is the document.
    private var stack = [HTMLElement(name: "#document")]

    mutating func take(_ token: Token) {
        switch token {
        case .text(let text):
            guard !text.isEmpty else { return }
            if case .text(let previous)? = stack[stack.count - 1].children.last {
                stack[stack.count - 1].children[stack[stack.count - 1].children.count - 1] = .text(previous + text)
            } else {
                stack[stack.count - 1].children.append(.text(text))
            }
        case .start(let name, let attributes):
            start(name, attributes)
        case .end(let name):
            end(name)
        }
    }

    mutating func finish() -> [HTMLNode] {
        while stack.count > 1 { pop() }
        return stack[0].children
    }

    private mutating func start(_ name: String, _ attributes: [String: String]) {
        if closesParagraph.contains(name) { close("p", within: scopeBoundaries) }
        switch name {
        case "li":
            close("li", within: scopeBoundaries.union(["ul", "ol"]))
        case "dt", "dd":
            close("dt", within: scopeBoundaries.union(["dl"]))
            close("dd", within: scopeBoundaries.union(["dl"]))
        case "tr":
            close("tr", within: ["table", "html"])
        case "td", "th":
            close("td", within: ["tr", "table", "html"])
            close("th", within: ["tr", "table", "html"])
        case "thead", "tbody", "tfoot":
            for section in ["thead", "tbody", "tfoot"] { close(section, within: ["table", "html"]) }
        case _ where headings.contains(name):
            if let current = stack.last?.name, headings.contains(current) { pop() }
        default:
            break
        }
        let element = HTMLElement(name: name, attributes: attributes)
        if voidElements.contains(name) || stack.count > HTMLParser.maxDepth {
            // Too deep: the element is kept without its own children, and its content goes to the parent.
            stack[stack.count - 1].children.append(.element(element))
        } else {
            stack.append(element)
        }
    }

    private mutating func end(_ name: String) {
        if name == "br" {
            stack[stack.count - 1].children.append(.element(HTMLElement(name: "br")))
            return
        }
        let boundaries: Set<String> = ["table", "tr", "td", "th", "thead", "tbody", "tfoot", "caption"].contains(name)
            ? ["html"] : scopeBoundaries
        close(name, within: boundaries)
    }

    /// Closes the nearest open `name` and everything opened inside it, unless a boundary comes first.
    private mutating func close(_ name: String, within boundaries: Set<String>) {
        var position = stack.count - 1
        while position > 0 {
            let open = stack[position].name
            if open == name {
                while stack.count > position { pop() }
                return
            }
            if boundaries.contains(open) { return }
            position -= 1
        }
    }

    private mutating func pop() {
        let element = stack.removeLast()
        stack[stack.count - 1].children.append(.element(element))
    }
}

// MARK: - Entities

/// Named entities seen in Canvas's editor output, beyond the five XML ones.
private let entityTable: [String: String] = [
    "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}",
    "rsquo": "\u{2019}", "lsquo": "\u{2018}", "rdquo": "\u{201D}", "ldquo": "\u{201C}", "sbquo": "\u{201A}", "bdquo": "\u{201E}",
    "ndash": "\u{2013}", "mdash": "\u{2014}", "hellip": "\u{2026}", "bull": "\u{2022}", "middot": "\u{B7}",
    "copy": "\u{A9}", "reg": "\u{AE}", "trade": "\u{2122}", "deg": "\u{B0}", "plusmn": "\u{B1}", "minus": "\u{2212}", "times": "\u{D7}",
    "divide": "\u{F7}", "frac12": "\u{BD}", "frac14": "\u{BC}", "frac34": "\u{BE}", "sup2": "\u{B2}", "sup3": "\u{B3}",
    "micro": "\u{B5}", "para": "\u{B6}", "sect": "\u{A7}", "laquo": "\u{AB}", "raquo": "\u{BB}", "cent": "\u{A2}",
    "pound": "\u{A3}", "euro": "\u{20AC}", "yen": "\u{A5}", "le": "\u{2264}", "ge": "\u{2265}", "ne": "\u{2260}",
    "asymp": "\u{2248}", "infin": "\u{221E}", "larr": "\u{2190}", "rarr": "\u{2192}", "uarr": "\u{2191}", "darr": "\u{2193}",
    "harr": "\u{2194}", "rArr": "\u{21D2}", "alpha": "\u{3B1}", "beta": "\u{3B2}", "gamma": "\u{3B3}", "delta": "\u{3B4}",
    "pi": "\u{3C0}", "sigma": "\u{3C3}", "mu": "\u{3BC}", "theta": "\u{3B8}", "lambda": "\u{3BB}", "omega": "\u{3C9}",
    "Delta": "\u{394}", "Sigma": "\u{3A3}", "Omega": "\u{3A9}", "check": "\u{2713}", "ensp": "\u{2002}", "emsp": "\u{2003}",
    "thinsp": "\u{2009}", "zwj": "\u{200D}", "zwnj": "\u{200C}", "shy": "\u{AD}",
    "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "ntilde": "ñ", "uuml": "ü", "ouml": "ö",
    "auml": "ä", "ccedil": "ç", "egrave": "è", "agrave": "à", "ecirc": "ê", "szlig": "ß",
    "Aacute": "Á", "Eacute": "É", "Iacute": "Í", "Oacute": "Ó", "Uacute": "Ú", "Ntilde": "Ñ", "Uuml": "Ü", "Ouml": "Ö",
    "Auml": "Ä", "Ccedil": "Ç", "iexcl": "¡", "iquest": "¿"
]

/// Decodes numeric entities and the named ones above. Unknown names stay as written.
func decodeHTMLEntities(_ text: String) -> String {
    guard text.contains("&") else { return text }
    return text.replacing(/&(#[xX][0-9a-fA-F]{1,6}|#[0-9]{1,7}|[a-zA-Z][a-zA-Z0-9]{1,9});/.matchingSemantics(.unicodeScalar)) { match in
        let code = String(match.output.1)
        guard code.hasPrefix("#") else {
            return entityTable[code] ?? entityTable[code.lowercased()] ?? String(match.output.0)
        }
        let digits = code.dropFirst()
        let value = digits.first.map { $0 == "x" || $0 == "X" } == true ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        guard let value, value != 0, let scalar = Unicode.Scalar(value) else { return "\u{FFFD}" }
        return String(Character(scalar))
    }
}
