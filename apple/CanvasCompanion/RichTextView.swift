import CanvasKit
import SwiftUI

/// Text an instructor wrote in Canvas: headings, paragraphs, lists, tables, quotes and code.
/// Links open in the browser. Images and videos show as links too, so nothing loads unless
/// you open it.
struct RichTextView: View {
    let text: RichText

    var body: some View {
        BlocksView(blocks: text.blocks)
            .textSelection(.enabled)
    }
}

private struct BlocksView: View {
    let blocks: [RichText.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                BlockView(block: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BlockView: View {
    let block: RichText.Block

    var body: some View {
        switch block {
        case .paragraph(let text):
            Text(text).fixedSize(horizontal: false, vertical: true)
        case .heading(let level, let text):
            Text(text)
                .font(level <= 2 ? .title3.weight(.semibold) : level == 3 ? .headline : .subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
        case .list(let list):
            ListBlock(list: list)
        case .quote(let blocks):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5).fill(.quaternary).frame(width: 3)
                // Nested blocks are type-erased: a view type can't contain itself.
                AnyView(BlocksView(blocks: blocks)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code(let code):
            ScrollView(.horizontal) {
                Text(code).font(.callout.monospaced()).padding(10)
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        case .table(let table):
            TableBlock(table: table)
        case .rule:
            Divider().padding(.vertical, 4)
        case .image(let image):
            OpensInBrowser(
                systemImage: "photo",
                title: image.description,
                detail: image.isOnCanvas ? "Image in Canvas" : "Image on \(image.url.host() ?? "the web")",
                url: image.url
            )
        case .embed(let embed):
            OpensInBrowser(systemImage: "play.rectangle", title: embed.title, detail: embed.url.host() ?? "Embedded content", url: embed.url)
        }
    }
}

private struct ListBlock: View {
    let list: RichText.List

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(list.items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(list.ordered ? "\(list.start + index)." : "•")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 18, alignment: .trailing)
                        .accessibilityHidden(!list.ordered)
                    AnyView(BlocksView(blocks: item))
                }
            }
        }
    }
}

/// Rows and columns with lines between the rows. Cells wrap to fit the width.
private struct TableBlock: View {
    let table: RichText.Table

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(Array(table.rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Divider() }
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        Text(cell.text)
                            .fontWeight(cell.isHeader ? .semibold : nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .gridCellColumns(cell.columns)
                    }
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.border))
    }
}

/// An image or video as a link: opening it is up to you.
private struct OpensInBrowser: View {
    let systemImage: String
    let title: String
    let detail: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).lineLimit(2).foregroundStyle(.primary)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(10)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens in your browser")
    }
}
