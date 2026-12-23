import Foundation
@testable import CanvasKit

/// Rich text as short lines that read like Markdown, so tests can say what they expect:
/// "## Heading", "**bold** _italic_ `code` ~~struck~~ [link](url)", "- item", "> quote",
/// "| *header | cell |", "image: description <url>" and "embed: title <url>".
func outline(_ text: RichText) -> [String] {
    outline(text.blocks)
}

func outline(_ blocks: [RichText.Block]) -> [String] {
    blocks.flatMap { block -> [String] in
        switch block {
        case .paragraph(let text):
            [markdown(text)]
        case .heading(let level, let text):
            [String(repeating: "#", count: level) + " " + markdown(text)]
        case .list(let list):
            list.items.enumerated().flatMap { index, item in
                let marker = list.ordered ? "\(list.start + index)." : "-"
                return outline(item).enumerated().map { line, text in line == 0 ? "\(marker) \(text)" : "  \(text)" }
            }
        case .quote(let inner):
            outline(inner).map { "> \($0)" }
        case .code(let code):
            ["```\(code)```"]
        case .table(let table):
            table.rows.map { row in
                "| " + row.map { cell in
                    (cell.isHeader ? "*" : "") + markdown(cell.text) + (cell.columns > 1 ? " (\(cell.columns))" : "")
                }.joined(separator: " | ") + " |"
            }
        case .rule:
            ["---"]
        case .image(let image):
            ["image: \(image.description) <\(image.url.absoluteString)>" + (image.isOnCanvas ? "" : " elsewhere")]
        case .embed(let embed):
            ["embed: \(embed.title) <\(embed.url.absoluteString)>"]
        }
    }
}

func markdown(_ text: AttributedString) -> String {
    text.runs.map { run in
        var piece = String(text[run.range].characters)
        let intent = run.inlinePresentationIntent ?? []
        if intent.contains(.code) { piece = "`\(piece)`" }
        if intent.contains(.emphasized) { piece = "_\(piece)_" }
        if intent.contains(.stronglyEmphasized) { piece = "**\(piece)**" }
        if intent.contains(.strikethrough) { piece = "~~\(piece)~~" }
        if let link = run.link { piece = "[\(piece)](\(link.absoluteString))" }
        return piece
    }.joined()
}

/// Every link in the text, in tables, lists and quotes too.
func links(_ blocks: [RichText.Block]) -> [URL] {
    blocks.flatMap { block -> [URL] in
        switch block {
        case .paragraph(let text), .heading(_, let text): text.runs.compactMap(\.link)
        case .list(let list): list.items.flatMap(links)
        case .quote(let inner): links(inner)
        case .table(let table): table.rows.joined().flatMap { $0.text.runs.compactMap(\.link) }
        case .image(let image): [image.url]
        case .embed(let embed): [embed.url]
        case .code, .rule: []
        }
    }
}
