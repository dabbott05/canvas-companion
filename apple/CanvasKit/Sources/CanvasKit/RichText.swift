import Foundation

/// Text an instructor wrote in Canvas (an announcement, the syllabus, an assignment's
/// instructions), ready to show. It's built from Canvas's HTML by keeping only the kinds of
/// content in `Block`, so scripts, styles, forms and anything else never get through. Reading it
/// loads nothing: a picture or video becomes a `CanvasMedia`, which the app loads with a
/// `MediaLibrary`, and other embedded pages become links you choose to open.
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
        /// A picture, video or recording.
        case media(CanvasMedia)
        /// Another embedded page, shown as a link to it.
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
            public var blocks: [Block]
            public var isHeader: Bool
            /// How many columns the cell spans. Cells under one that spans rows are empty.
            public var columns: Int

            public init(blocks: [Block], isHeader: Bool, columns: Int) {
                self.blocks = blocks
                self.isHeader = isHeader
                self.columns = columns
            }
        }

        public var rows: [[Cell]]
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

    /// Every link in the text, in order, once each: in paragraphs, headings, lists, quotes and tables,
    /// and on pictures.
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
                case .table(let table): table.rows.joined().forEach { visit($0.blocks) }
                case .media(let media):
                    if media.isLinked, !found.contains(where: { $0.url == media.link }) {
                        found.append(Link(text: media.name ?? "", url: media.link))
                    }
                case .code, .rule, .embed: break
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
    case .table(let table): table.rows.map { $0.map { $0.blocks.map(plain).joined(separator: "\n") }.joined(separator: "\t") }.joined(separator: "\n")
    case .rule: ""
    case .media(let media): media.name ?? media.kind.name
    case .embed(let embed): embed.title
    }
}

// MARK: - Building

private struct InlineStyle {
    var intent: InlinePresentationIntent = []
    var link: URL?
    var script: Script?

    enum Script { case above, below }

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
        case "sup", "sub":
            var inner = style
            inner.script = name == "sup" ? .above : .below
            visit(element.children, inner)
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
            if let url = webURL(element["src"]) { embed(element, url) }
        case "video", "audio":
            flush()
            let source = element["src"] ?? element.children.lazy.compactMap { node -> String? in
                if case .element(let child) = node, child.name == "source" { return child["src"] }
                return nil
            }.first
            if let url = webURL(source) { media(name == "video" ? .video : .audio, element, url, style) }
        case "dt":
            flush()
            visit(element.children, style.adding(.stronglyEmphasized))
            flush()
        case _ where blockElements.contains(name):
            flush()
            visit(element.children, style)
            flush()
        default:
            // span, font, u and anything unknown: just their content.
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
        switch style.script {
        case .above: collapsed = superscript(collapsed)
        case .below: collapsed = `subscript`(collapsed)
        case nil: break
        }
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
                    cells.append(RichText.Table.Cell(blocks: [], isHeader: false, columns: 1))
                    carried[column] = left - 1
                    column += 1
                }
            }
            for cell in rawRow {
                fillCarried()
                let columns = min(max(Int(cell["colspan"] ?? "") ?? 1, 1), 50)
                let rowSpan = min(max(Int(cell["rowspan"] ?? "") ?? 1, 1), 500)
                let content = blocks(of: cell.children, style)
                cells.append(RichText.Table.Cell(blocks: content, isHeader: cell.name == "th", columns: columns))
                if rowSpan > 1 {
                    for covered in column ..< column + columns { carried[covered] = rowSpan - 1 }
                }
                column += columns
            }
            fillCarried()
            if cells.contains(where: { !$0.blocks.isEmpty }) { rows.append(cells) }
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

    // MARK: Pictures, videos and links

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
        guard !isTrackingPixel(element) else { return }
        guard let url = webURL(element["src"]) else {
            if let alt = nonEmpty(element["alt"]) { append(alt, style.adding(.emphasized)) }
            return
        }
        // An icon in a sentence would break the sentence up, so it's words instead.
        if let width = size(element, "width"), let height = size(element, "height"), max(width, height) <= 32 {
            guard !isDecorative(element) || style.link != nil else { return }
            var words = style
            words.link = style.link ?? url
            append(CanvasMedia.label(CanvasMedia.Kind.image.name, name(of: element, url)), words)
            return
        }
        media(.image, element, url, style)
    }

    /// A video in a frame, when it's one the app can play. Other embedded pages are links.
    private mutating func embed(_ element: HTMLElement, _ url: URL) {
        if let player = EmbeddedPlayer(url) {
            add(.video, element, url, from: .player(player), InlineStyle())
        } else if sameOrigin(url, baseURL), let recording = canvasRecording(url) {
            let type = element["data-media-type"] ?? URLComponents(url: url, resolvingAgainstBaseURL: true)?
                .queryItems?.first { $0.name == "type" }?.value
            add(type == "audio" ? .audio : .video, element, url, from: recording, InlineStyle())
        } else {
            blocks.append(.embed(RichText.Embed(title: nonEmpty(element["title"]) ?? "Embedded content", url: url)))
        }
    }

    private mutating func media(_ kind: CanvasMedia.Kind, _ element: HTMLElement, _ url: URL, _ style: InlineStyle) {
        add(kind, element, url, from: canvasFile(url).map { .canvasFile(id: $0, original: url) } ?? .web(url), style)
    }

    private mutating func add(
        _ kind: CanvasMedia.Kind, _ element: HTMLElement, _ url: URL, from source: CanvasMedia.Source, _ style: InlineStyle
    ) {
        flush()
        blocks.append(.media(CanvasMedia(
            kind: kind,
            source: source,
            name: name(of: element, url),
            isDecorative: kind == .image && isDecorative(element),
            link: style.link ?? url,
            isLinked: style.link != nil,
            width: size(element, "width"),
            height: size(element, "height"),
            site: sameOrigin(url, baseURL) ? nil : url.host()
        )))
    }

    /// The instructor's description or title for it, or its file name.
    private func name(of element: HTMLElement, _ url: URL) -> String? {
        nonEmpty(element["alt"]) ?? nonEmpty(element["title"]) ?? (element.name == "iframe" ? nil : fileName(url))
    }

    /// "/courses/1/files/2/preview" is file 2. Only on your Canvas site: a number in another
    /// site's address means nothing to Canvas.
    private func canvasFile(_ url: URL) -> String? {
        guard sameOrigin(url, baseURL) else { return nil }
        return (url.path().firstMatch(of: /^(?:\/(?:courses|groups|users)\/[0-9~]+)?\/files\/([0-9]+(?:~[0-9]+)?)(?:\/|$)/)?.1).map(String.init)
    }

    /// Canvas's own player, which shows either a file or something from its media recorder.
    private func canvasRecording(_ url: URL) -> CanvasMedia.Source? {
        if let file = url.path().firstMatch(of: /^\/media_attachments_iframe\/([0-9]+(?:~[0-9]+)?)\/?$/) {
            return .canvasFile(id: String(file.1), original: url)
        }
        if let recording = url.path().firstMatch(of: /^\/media_objects_iframe\/([A-Za-z0-9_-]+)\/?$/) {
            return .canvasRecording(id: String(recording.1))
        }
        return nil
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

    /// A web address for a picture, a video or another page.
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
    let style = declarations(element)
    return [element["width"], element["height"], style["width"], style["height"]].compactMap(pixels).contains { $0 <= 2 }
}

/// The "width" or "height" the HTML gives, in points. Percentages don't count.
private func size(_ element: HTMLElement, _ side: String) -> Double? {
    pixels(declarations(element)[side]) ?? pixels(element[side])
}

private func pixels(_ value: String?) -> Double? {
    guard let value = value?.trimmingCharacters(in: .whitespaces).lowercased(),
          let number = Double(value.hasSuffix("px") ? String(value.dropLast(2)) : value), number.isFinite
    else { return nil }
    return number
}

/// What the element's own style says, by name.
private func declarations(_ element: HTMLElement) -> [String: String] {
    var declared: [String: String] = [:]
    for declaration in (element["style"] ?? "").lowercased().filter({ !$0.isWhitespace }).split(separator: ";") {
        let parts = declaration.split(separator: ":", maxSplits: 1)
        if parts.count == 2, declared[String(parts[0])] == nil { declared[String(parts[0])] = String(parts[1]) }
    }
    return declared
}

/// Marked as decoration in the editor, so there's nothing for VoiceOver to describe.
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

// MARK: - Raised and lowered text

// Without these, 10<sup>-3</sup> would read "10-3" and H<sub>2</sub>O "H2O".

private let superscripts: [Character: Character] = [
    "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
    "+": "⁺", "-": "⁻", "−": "⁻", "–": "⁻", "=": "⁼", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ", " ": " "
]
private let subscripts: [Character: Character] = [
    "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
    "+": "₊", "-": "₋", "−": "₋", "–": "₋", "=": "₌", "(": "₍", ")": "₎", " ": " "
]

private func superscript(_ text: String) -> String {
    // 1st, 2nd, footnote marks and the like read fine as they are.
    if text.hasPrefix("[") || ["st", "nd", "rd", "th", "*", "†", "®", "™", "°"].contains(text.lowercased()) { return text }
    if text == "TM" { return "™" }
    return script(text, superscripts, mark: "^")
}

private func `subscript`(_ text: String) -> String { script(text, subscripts, mark: "_") }

/// The small characters when there's one for each, or "^x" and "^(kt)" when there isn't.
private func script(_ text: String, _ characters: [Character: Character], mark: String) -> String {
    let small = text.compactMap { characters[$0] }
    if small.count == text.count { return String(small) }
    return text.count == 1 ? mark + text : "\(mark)(\(text))"
}
