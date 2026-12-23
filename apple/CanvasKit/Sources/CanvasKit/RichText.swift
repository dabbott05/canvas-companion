import Foundation

/// Text an instructor wrote in Canvas (an announcement, the syllabus, an assignment's
/// instructions), ready to show. It's built from Canvas's HTML by keeping only the kinds of
/// content in `Block`, so scripts, styles, forms and anything else never get through, and
/// nothing in it loads on its own: images and embedded videos become links you choose to open.
public struct RichText: Sendable, Equatable {
    public enum Block: Sendable, Equatable {
        /// Text with bold, italic, code, strikethrough and links. Line breaks are "\n".
        case paragraph(AttributedString)
        /// Level 1 to 6, as in <h1> to <h6>.
        case heading(level: Int, AttributedString)
        case list(List)
        case quote([Block])
        /// Preformatted text, with its spacing kept.
        case code(String)
        case table(Table)
        /// A horizontal line.
        case rule
        /// An image, shown as a link to it.
        case image(Image)
        /// A video or other embedded page, shown as a link to it.
        case embed(Embed)
    }

    public struct List: Sendable, Equatable {
        public var ordered: Bool
        /// The first number, for an ordered list.
        public var start: Int
        public var items: [[Block]]
    }

    public struct Table: Sendable, Equatable {
        public struct Cell: Sendable, Equatable {
            public var text: AttributedString
            public var isHeader: Bool
            /// How many columns the cell spans. Cells under one that spans rows are empty.
            public var columns: Int
        }

        public var rows: [[Cell]]
    }

    public struct Image: Sendable, Equatable {
        /// The image's description, title or file name.
        public var description: String
        public var url: URL
        /// On your Canvas site, as opposed to somewhere else on the web.
        public var isOnCanvas: Bool
    }

    public struct Embed: Sendable, Equatable {
        public var title: String
        public var url: URL
    }

    /// A link in the text.
    public struct Link: Sendable, Equatable {
        public var text: String
        public var url: URL

        /// Goes to a file: one in Canvas, or a PDF or Word document anywhere.
        public var isFile: Bool {
            url.path().contains(/\/files\/\d+/) || ["pdf", "doc", "docx"].contains(url.pathExtension.lowercased())
        }
    }

    public var blocks: [Block]

    public var isEmpty: Bool { blocks.isEmpty }

    public init(blocks: [Block]) {
        self.blocks = blocks
    }

    /// Reads Canvas's HTML. Links without a site are on `baseURL`, your Canvas site.
    public init(html: String?, baseURL: URL) {
        guard let html, !html.isEmpty else {
            self.init(blocks: [])
            return
        }
        var builder = RichTextBuilder(baseURL: baseURL)
        builder.visit(HTMLParser.parse(html), InlineStyle())
        builder.flush()
        self.init(blocks: builder.blocks)
    }

    /// The text without formatting, one block to a line, for searching and checks.
    public var plainText: String {
        blocks.map(plain).joined(separator: "\n")
    }

    /// Every link in the text, in order, once each: in paragraphs, headings, lists, quotes and tables.
    public var links: [Link] {
        var found: [Link] = []
        func add(_ text: AttributedString) {
            var previous: URL?
            for run in text.runs {
                defer { previous = run.link }
                guard let url = run.link else { continue }
                let words = String(text[run.range].characters).trimmingCharacters(in: .whitespacesAndNewlines)
                if previous == url, let index = found.lastIndex(where: { $0.url == url }) {
                    // One link whose text changes formatting part way: keep its words together.
                    found[index].text = [found[index].text, words].filter { !$0.isEmpty }.joined(separator: " ")
                } else if !found.contains(where: { $0.url == url }) {
                    found.append(Link(text: words, url: url))
                }
            }
        }
        func visit(_ blocks: [Block]) {
            for block in blocks {
                switch block {
                case .paragraph(let text), .heading(_, let text): add(text)
                case .list(let list): list.items.forEach(visit)
                case .quote(let inner): visit(inner)
                case .table(let table): table.rows.joined().forEach { add($0.text) }
                case .code, .rule, .image, .embed: break
                }
            }
        }
        visit(blocks)
        return found.map { $0.text.isEmpty ? Link(text: $0.url.lastPathComponent, url: $0.url) : $0 }
    }
}

private func plain(_ block: RichText.Block) -> String {
    switch block {
    case .paragraph(let text), .heading(_, let text): String(text.characters)
    case .list(let list): list.items.map { $0.map(plain).joined(separator: "\n") }.joined(separator: "\n")
    case .quote(let blocks): blocks.map(plain).joined(separator: "\n")
    case .code(let code): code
    case .table(let table): table.rows.map { $0.map { String($0.text.characters) }.joined(separator: "\t") }.joined(separator: "\n")
    case .rule: ""
    case .image(let image): image.description
    case .embed(let embed): embed.title
    }
}

// MARK: - Building

private struct InlineStyle {
    var intent: InlinePresentationIntent = []
    var link: URL?

    func adding(_ more: InlinePresentationIntent) -> InlineStyle {
        var style = self
        style.intent.formUnion(more)
        return style
    }
}

/// Elements dropped with everything inside them.
private let droppedElements: Set<String> = [
    "script", "style", "head", "title", "meta", "link", "base", "template", "noscript", "svg", "math", "object", "embed",
    "applet", "canvas", "map", "area", "input", "select", "option", "optgroup", "textarea", "button", "datalist",
    "output", "progress", "meter", "param", "track", "source", "frame", "frameset", "noframes", "noembed", "dialog",
    "slot", "plaintext", "xmp"
]

/// Elements that are their own paragraphs, or hold paragraphs.
private let blockElements: Set<String> = [
    "p", "div", "section", "article", "header", "footer", "main", "aside", "nav", "address", "center", "figure",
    "figcaption", "details", "summary", "fieldset", "legend", "form", "hgroup", "dl", "dd", "li", "caption", "body", "html"
]

private let headingLevels: [String: Int] = ["h1": 1, "h2": 2, "h3": 3, "h4": 4, "h5": 5, "h6": 6]

private let inlineIntents: [String: InlinePresentationIntent] = [
    "strong": .stronglyEmphasized, "b": .stronglyEmphasized,
    "em": .emphasized, "i": .emphasized, "cite": .emphasized, "dfn": .emphasized, "var": .emphasized,
    "code": .code, "kbd": .code, "samp": .code, "tt": .code,
    "s": .strikethrough, "strike": .strikethrough, "del": .strikethrough
]

private struct RichTextBuilder {
    let baseURL: URL
    private(set) var blocks: [RichText.Block] = []
    /// The paragraph being built.
    private var line = AttributedString()

    init(baseURL: URL) {
        self.baseURL = baseURL
    }

    mutating func visit(_ nodes: [HTMLNode], _ style: InlineStyle) {
        for node in nodes {
            switch node {
            case .text(let text): append(text, style)
            case .element(let element): visit(element, style)
            }
        }
    }

    /// Ends the paragraph being built, if it has any text.
    mutating func flush() {
        if let text = trimmed(line) { blocks.append(.paragraph(text)) }
        line = AttributedString()
    }

    private mutating func visit(_ element: HTMLElement, _ style: InlineStyle) {
        let name = element.name
        guard !droppedElements.contains(name), !isHidden(element) else { return }
        if let intent = inlineIntents[name] {
            visit(element.children, style.adding(intent))
            return
        }
        if let level = headingLevels[name] {
            heading(level, element, style)
            return
        }
        switch name {
        case "br":
            line += AttributedString("\n")
        case "a":
            var inner = style
            if let url = linkURL(element["href"]) { inner.link = url }
            visit(element.children, inner)
        case "img":
            image(element, style)
        case "ul", "ol":
            flush()
            list(element, style)
        case "blockquote":
            flush()
            let inner = blocks(of: element.children, style)
            if !inner.isEmpty { blocks.append(.quote(inner)) }
        case "pre":
            flush()
            var code = preformatted(element.children)
            if code.hasPrefix("\n") { code.removeFirst() }
            while let last = code.last, last.isWhitespace { code.removeLast() }
            if !code.isEmpty { blocks.append(.code(code)) }
        case "table":
            flush()
            table(element, style)
        case "hr":
            flush()
            blocks.append(.rule)
        case "iframe":
            flush()
            if let url = webURL(element["src"]) {
                blocks.append(.embed(RichText.Embed(title: nonEmpty(element["title"]) ?? "Embedded content", url: url)))
            }
        case "video", "audio":
            flush()
            let source = element["src"] ?? element.children.lazy.compactMap { node -> String? in
                if case .element(let child) = node, child.name == "source" { return child["src"] }
                return nil
            }.first
            if let url = webURL(source) {
                let title = nonEmpty(element["title"]) ?? (name == "video" ? "Video" : "Audio")
                blocks.append(.embed(RichText.Embed(title: title, url: url)))
            }
        case "dt":
            flush()
            visit(element.children, style.adding(.stronglyEmphasized))
            flush()
        case _ where blockElements.contains(name):
            flush()
            visit(element.children, style)
            flush()
        default:
            // span, font, u, sub, sup and anything unknown: just their content.
            visit(element.children, style)
        }
    }

    // MARK: Text

    /// Adds text, with runs of spaces and line breaks shown as one space, as browsers do.
    private mutating func append(_ text: String, _ style: InlineStyle) {
        var collapsed = text.replacing(/[ \t\n\r\u{0C}]+/, with: " ")
        let last = line.characters.last
        if collapsed.hasPrefix(" "), last == nil || last == " " || last == "\n" { collapsed.removeFirst() }
        guard !collapsed.isEmpty else { return }
        var run = AttributedString(collapsed)
        if !style.intent.isEmpty { run.inlinePresentationIntent = style.intent }
        if let link = style.link { run.link = link }
        line += run
    }

    /// The text of a <pre>, with its spacing kept.
    private func preformatted(_ nodes: [HTMLNode]) -> String {
        nodes.map { node in
            switch node {
            case .text(let text): return text
            case .element(let element):
                if element.name == "br" { return "\n" }
                if droppedElements.contains(element.name) || isHidden(element) { return "" }
                return preformatted(element.children)
            }
        }.joined()
    }

    // MARK: Structure

    /// The blocks inside an element, built on their own.
    private func blocks(of nodes: [HTMLNode], _ style: InlineStyle) -> [RichText.Block] {
        var builder = RichTextBuilder(baseURL: baseURL)
        builder.visit(nodes, style)
        builder.flush()
        return builder.blocks
    }

    private mutating func heading(_ level: Int, _ element: HTMLElement, _ style: InlineStyle) {
        flush()
        var title = AttributedString()
        var rest: [RichText.Block] = []
        for block in blocks(of: element.children, style) {
            if case .paragraph(let text) = block {
                if !title.characters.isEmpty { title += AttributedString(" ") }
                title += text
            } else {
                rest.append(block)
            }
        }
        if !title.characters.isEmpty { blocks.append(.heading(level: level, title)) }
        blocks += rest
    }

    private mutating func list(_ element: HTMLElement, _ style: InlineStyle) {
        var items: [[RichText.Block]] = []
        for child in element.children {
            switch child {
            case .element(let item) where item.name == "li":
                if !isHidden(item) { items.append(blocks(of: item.children, style)) }
            case .element(let nested) where nested.name == "ul" || nested.name == "ol":
                // A list straight inside a list belongs to the item before it.
                let nestedBlocks = blocks(of: [child], style)
                if items.isEmpty { items.append(nestedBlocks) } else { items[items.count - 1] += nestedBlocks }
            case .text(let text) where text.allSatisfy(\.isWhitespace):
                continue
            default:
                items.append(blocks(of: [child], style))
            }
        }
        items.removeAll(where: \.isEmpty)
        guard !items.isEmpty else { return }
        let start = Int(element["start"]?.trimmingCharacters(in: .whitespaces) ?? "") ?? 1
        blocks.append(.list(RichText.List(ordered: element.name == "ol", start: start, items: items)))
    }

    private mutating func table(_ element: HTMLElement, _ style: InlineStyle) {
        for child in element.children {
            if case .element(let caption) = child, caption.name == "caption" {
                blocks += blocks(of: caption.children, style.adding(.stronglyEmphasized))
            }
        }
        let rawRows = tableRows(element)
        // A table with one column is layout, not data: its cells are shown as ordinary content.
        if rawRows.allSatisfy({ $0.count <= 1 }) {
            for cell in rawRows.joined() { blocks += blocks(of: cell.children, style) }
            return
        }
        var rows: [[RichText.Table.Cell]] = []
        var carried: [Int: Int] = [:] // column → rows still covered by a cell above
        for rawRow in rawRows {
            var cells: [RichText.Table.Cell] = []
            var column = 0
            func fillCarried() {
                while let left = carried[column], left > 0 {
                    cells.append(RichText.Table.Cell(text: AttributedString(), isHeader: false, columns: 1))
                    carried[column] = left - 1
                    column += 1
                }
            }
            for cell in rawRow {
                fillCarried()
                let columns = min(max(Int(cell["colspan"] ?? "") ?? 1, 1), 50)
                let rowSpan = min(max(Int(cell["rowspan"] ?? "") ?? 1, 1), 500)
                let text = flattened(blocks(of: cell.children, style))
                cells.append(RichText.Table.Cell(text: text, isHeader: cell.name == "th", columns: columns))
                if rowSpan > 1 {
                    for covered in column ..< column + columns { carried[covered] = rowSpan - 1 }
                }
                column += columns
            }
            fillCarried()
            if cells.contains(where: { !$0.text.characters.isEmpty }) { rows.append(cells) }
        }
        if !rows.isEmpty { blocks.append(.table(RichText.Table(rows: rows))) }
    }

    /// The table's rows, with their cells, leaving out tables inside cells.
    private func tableRows(_ table: HTMLElement) -> [[HTMLElement]] {
        var rows: [[HTMLElement]] = []
        func collect(_ nodes: [HTMLNode]) {
            for case .element(let element) in nodes where !isHidden(element) {
                switch element.name {
                case "tr":
                    rows.append(element.children.compactMap { node in
                        guard case .element(let cell) = node, cell.name == "td" || cell.name == "th", !isHidden(cell) else { return nil }
                        return cell
                    })
                case "thead", "tbody", "tfoot":
                    collect(element.children)
                default:
                    break
                }
            }
        }
        collect(table.children)
        return rows
    }

    /// Blocks as one run of text, for a table cell.
    private func flattened(_ blocks: [RichText.Block]) -> AttributedString {
        var text = AttributedString()
        func add(_ piece: AttributedString) {
            guard !piece.characters.isEmpty else { return }
            if !text.characters.isEmpty { text += AttributedString("\n") }
            text += piece
        }
        for block in blocks {
            switch block {
            case .paragraph(let line), .heading(_, let line):
                add(line)
            case .list(let list):
                for (index, item) in list.items.enumerated() {
                    add(AttributedString(list.ordered ? "\(list.start + index). " : "• ") + flattened(item))
                }
            case .quote(let inner):
                add(flattened(inner))
            case .code(let code):
                var run = AttributedString(code)
                run.inlinePresentationIntent = .code
                add(run)
            case .table(let table):
                for row in table.rows {
                    add(row.map(\.text).reduce(into: AttributedString()) { line, cell in
                        if !line.characters.isEmpty { line += AttributedString("  ") }
                        line += cell
                    })
                }
            case .rule:
                break
            case .image(let image):
                var run = AttributedString("Image: \(image.description)")
                run.link = image.url
                add(run)
            case .embed(let embed):
                var run = AttributedString(embed.title)
                run.link = embed.url
                add(run)
            }
        }
        return text
    }

    // MARK: Images and links

    private mutating func image(_ element: HTMLElement, _ style: InlineStyle) {
        // Canvas's equation editor makes images of LaTeX: show the LaTeX instead.
        let classes = (element["class"] ?? "").split(whereSeparator: \.isWhitespace)
        if classes.contains("equation_image") || element["data-equation-content"] != nil {
            let latex = nonEmpty(element["data-equation-content"])
                ?? nonEmpty(element["alt"]).map { $0.hasPrefix("LaTeX: ") ? String($0.dropFirst(7)) : $0 }
                ?? nonEmpty(element["title"])
            if let latex { append(latex, style.adding(.code)) }
            return
        }
        guard !isTrackingPixel(element), !isDecorative(element) else { return }
        guard let url = webURL(element["src"]) else {
            if let alt = nonEmpty(element["alt"]) { append(alt, style.adding(.emphasized)) }
            return
        }
        flush()
        blocks.append(.image(RichText.Image(
            description: nonEmpty(element["alt"]) ?? nonEmpty(element["title"]) ?? fileName(url) ?? "Image",
            url: url,
            isOnCanvas: url.host()?.lowercased() == baseURL.host()?.lowercased()
        )))
    }

    /// A link that can be opened: on the web or an email address. Links within the page
    /// ("#section") and ones that run code ("javascript:") aren't.
    private func linkURL(_ href: String?) -> URL? {
        guard let href = nonEmpty(href), !href.hasPrefix("#"),
              let url = URL(string: href, relativeTo: baseURL)?.absoluteURL,
              let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme)
        else { return nil }
        return url
    }

    /// A web address for an image or a video.
    private func webURL(_ source: String?) -> URL? {
        guard let url = linkURL(source), url.scheme?.lowercased() != "mailto" else { return nil }
        return url
    }
}

// MARK: - Element checks

/// Hidden on the page, or only for screen readers (Canvas adds "Links to an external site." that way).
private func isHidden(_ element: HTMLElement) -> Bool {
    if element["hidden"] != nil { return true }
    let classes = (element["class"] ?? "").split(whereSeparator: \.isWhitespace)
    if classes.contains("screenreader-only") || classes.contains("hidden-readable") { return true }
    let style = (element["style"] ?? "").lowercased().filter { !$0.isWhitespace }
    return style.contains("display:none") || style.contains("visibility:hidden")
}

/// An image a pixel or two across: used to track who reads a page, not to show anything.
private func isTrackingPixel(_ element: HTMLElement) -> Bool {
    func pixels(_ value: String?) -> Double? {
        guard let value = value?.trimmingCharacters(in: .whitespaces).lowercased() else { return nil }
        return Double(value.hasSuffix("px") ? String(value.dropLast(2)) : value)
    }
    let style = (element["style"] ?? "").lowercased().filter { !$0.isWhitespace }
    var declared: [String: String] = [:]
    for declaration in style.split(separator: ";") {
        let parts = declaration.split(separator: ":", maxSplits: 1)
        if parts.count == 2, declared[String(parts[0])] == nil { declared[String(parts[0])] = String(parts[1]) }
    }
    let sizes = [element["width"], element["height"], declared["width"], declared["height"]].compactMap(pixels)
    return sizes.contains { $0 <= 2 }
}

/// Marked as decoration by the editor, so there's nothing to describe.
private func isDecorative(_ element: HTMLElement) -> Bool {
    element["role"] == "presentation" || element["data-decorative"] == "true"
}

private func nonEmpty(_ text: String?) -> String? {
    guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
    return text
}

/// "diagram.png" from a link to it. Canvas's own file links end in "preview" or "download", so those have none.
private func fileName(_ url: URL) -> String? {
    let name = url.lastPathComponent
    return name.contains(".") ? name.removingPercentEncoding ?? name : nil
}

/// Text without blank space at either end, or nil if there's nothing else.
private func trimmed(_ text: AttributedString) -> AttributedString? {
    let characters = text.characters
    guard let first = characters.firstIndex(where: { !$0.isWhitespace }),
          let last = characters.lastIndex(where: { !$0.isWhitespace })
    else { return nil }
    return AttributedString(text[first ... last])
}
