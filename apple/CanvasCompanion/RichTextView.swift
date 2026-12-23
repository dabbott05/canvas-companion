import CanvasKit
import SwiftUI

/// Text an instructor wrote in Canvas: headings, paragraphs, lists, tables, quotes and code.
/// Links open in the browser. `CanvasMediaView` shows the pictures and videos, and other embedded
/// pages are links.
struct RichTextView: View {
    let text: RichText

    var body: some View {
        BlocksView(blocks: text.blocks)
            .textSelection(.enabled)
    }
}

extension EnvironmentValues {
    /// Loads the pictures and videos on a course's pages. `CourseSubpage` sets it.
    @Entry var mediaLibrary: MediaLibrary?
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
    @Environment(\.mediaLibrary) private var library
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
        case .media(let media):
            if let library {
                CanvasMediaView(media: media, library: library)
            } else {
                OpensInBrowser(
                    systemImage: media.kind == .image ? "photo" : "play.rectangle",
                    title: media.name ?? media.label,
                    detail: media.site ?? "In Canvas",
                    url: media.link
                )
            }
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

/// Rows and columns with lines between the rows. Wide columns wrap to fit the screen, and when
/// that isn't enough the table scrolls sideways.
private struct TableBlock: View {
    let table: RichText.Table

    @State private var available: CGFloat = 0
    /// How wide a column can get, and how narrow it can be made to fit the screen.
    @ScaledMetric(relativeTo: .body) private var widest: CGFloat = 280
    @ScaledMetric(relativeTo: .body) private var narrowest: CGFloat = 120

    var body: some View {
        ScrollView(.horizontal) {
            TableLayout(available: available, widest: widest, narrowest: narrowest) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    ForEach(Array(row.enumerated()), id: \.offset) { cellIndex, cell in
                        // Type-erased, since a cell can hold another table.
                        AnyView(BlocksView(blocks: cell.blocks))
                            .fontWeight(cell.isHeader ? .semibold : nil)
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .overlay(alignment: .top) { if rowIndex > 0 { Divider() } }
                            .layoutValue(key: TableLayout.Place.self, value: TableLayout.Cell(
                                row: rowIndex,
                                column: row[..<cellIndex].reduce(0) { $0 + $1.columns },
                                columns: cell.columns
                            ))
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
    }

    /// Short rows get an empty cell at the end, so the lines go all the way across.
    private var rows: [[RichText.Table.Cell]] {
        func width(_ row: [RichText.Table.Cell]) -> Int { row.reduce(0) { $0 + $1.columns } }
        let columns = table.rows.map(width).max() ?? 0
        return table.rows.map { row in
            let missing = columns - width(row)
            return missing > 0 ? row + [RichText.Table.Cell(blocks: [], isHeader: false, columns: missing)] : row
        }
    }
}

/// Sizes a table the way a browser does. `Grid` gives every row the same share of the height,
/// which cuts off the last row when one has much more text than the others.
private struct TableLayout: Layout {
    struct Cell {
        var row = 0
        var column = 0
        var columns = 1
    }

    struct Place: LayoutValueKey {
        static let defaultValue = Cell()
    }

    let available: CGFloat
    let widest: CGFloat
    let narrowest: CGFloat

    func makeCache(subviews: Subviews) -> (widths: [CGFloat], heights: [CGFloat]) { measure(subviews) }

    func updateCache(_ cache: inout (widths: [CGFloat], heights: [CGFloat]), subviews: Subviews) { cache = measure(subviews) }

    private func measure(_ subviews: Subviews) -> (widths: [CGFloat], heights: [CGFloat]) {
        let cells = subviews.map { $0[Place.self] }
        var widths = [CGFloat](repeating: 0, count: cells.map { $0.column + $0.columns }.max() ?? 0)
        var heights = [CGFloat](repeating: 0, count: (cells.map(\.row).max() ?? -1) + 1)

        // Each column is as wide as its widest cell, up to the limit.
        for (view, cell) in zip(subviews, cells) where cell.columns == 1 {
            widths[cell.column] = max(widths[cell.column], min(view.sizeThatFits(.unspecified).width, widest))
        }
        // Then a cell over several columns widens the last one if it has to.
        for (view, cell) in zip(subviews, cells) where cell.columns > 1 {
            let range = cell.column..<(cell.column + cell.columns)
            let needed = min(view.sizeThatFits(.unspecified).width, widest) - widths[range].reduce(0, +)
            if needed > 0 { widths[range.upperBound - 1] += needed }
        }
        // Take what doesn't fit from the wide columns, unless that would squeeze them too much.
        let extra = widths.reduce(0, +) - available
        let spare = widths.reduce(0) { $0 + max($1 - narrowest, 0) }
        if available > 0, extra > 0, spare >= extra {
            widths = widths.map { $0 - max($0 - narrowest, 0) * extra / spare }
        }
        for (view, cell) in zip(subviews, cells) {
            let height = view.sizeThatFits(ProposedViewSize(width: width(of: cell, widths), height: nil)).height
            heights[cell.row] = max(heights[cell.row], height)
        }
        return (widths, heights)
    }

    private func width(of cell: Cell, _ widths: [CGFloat]) -> CGFloat {
        widths[cell.column..<(cell.column + cell.columns)].reduce(0, +)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout (widths: [CGFloat], heights: [CGFloat])) -> CGSize {
        CGSize(width: cache.widths.reduce(0, +), height: cache.heights.reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout (widths: [CGFloat], heights: [CGFloat])) {
        for view in subviews {
            let cell = view[Place.self]
            view.place(
                at: CGPoint(
                    x: bounds.minX + cache.widths[..<cell.column].reduce(0, +),
                    y: bounds.minY + cache.heights[..<cell.row].reduce(0, +)
                ),
                proposal: ProposedViewSize(width: width(of: cell, cache.widths), height: cache.heights[cell.row])
            )
        }
    }
}

/// An embedded page as a link: opening it is up to you.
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
