import CanvasKit
import SwiftUI

// The dashboard's lists: Coming up (grouped by day), Missing and Announcements.
// Ported from DueList, MissingList and AnnouncementList in src/renderer/src/Dashboard.tsx.

struct DueList: View {
    let items: [DueItem]
    let now: Date
    /// Show each item's course name (not needed when the dashboard is filtered to one course).
    let showCourse: Bool
    /// Narrow screens: the status goes under the time, leaving the title more room.
    let compact: Bool
    let colors: CoursePalette

    private struct Day: Identifiable {
        let id: Date
        let label: String
        var items: [DueItem]
    }

    /// Items grouped by the day they're due, keeping their order.
    private var days: [Day] {
        let calendar = Calendar.current
        var days: [Day] = []
        for item in items {
            let start = calendar.startOfDay(for: item.dueAt)
            if days.last?.id == start {
                days[days.count - 1].items.append(item)
            } else {
                days.append(Day(id: start, label: Format.dayLabel(item.dueAt, now: now, calendar: calendar), items: [item]))
            }
        }
        return days
    }

    var body: some View {
        if items.isEmpty {
            EmptyText("Nothing due in the next two weeks.")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(days) { day in
                    Text(day.label.uppercased())
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.top, 10)
                        .padding(.bottom, 2)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(day.items) { item in
                        DueRow(item: item, now: now, showCourse: showCourse, compact: compact, color: colors(item.courseID))
                    }
                }
            }
        }
    }
}

private struct DueRow: View {
    let item: DueItem
    let now: Date
    let showCourse: Bool
    let compact: Bool
    let color: Color

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LinkRow(url: item.url) {
            if typeSize.isAccessibilitySize {
                // The time and status under the title, so the title keeps the whole width.
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    CourseDot(color: color).alignedToFirstLine()
                    VStack(alignment: .leading, spacing: 2) {
                        title
                        meta
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { time; badge }
                            VStack(alignment: .leading, spacing: 4) { time; badge }
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                row
            }
        }
    }

    private var title: some View {
        Text(item.title)
            .fontWeight(.medium)
            .foregroundStyle(item.isOpen ? .primary : .secondary)
    }

    private var meta: some View {
        Text([item.kind.label, showCourse ? item.courseName : nil, Format.points(item.points)].compactMap { $0 }.joined(separator: " · "))
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var row: some View {
        HStack(spacing: 10) {
            CourseDot(color: color)
            VStack(alignment: .leading, spacing: 1) {
                title.lineLimit(1)
                meta.lineLimit(1)
            }
            Spacer(minLength: 8)
            if compact {
                VStack(alignment: .trailing, spacing: 3) {
                    time
                    badge
                }
            } else {
                badge
                time.frame(minWidth: 60, alignment: .trailing)
            }
        }
    }

    @ViewBuilder
    private var badge: some View {
        if let badge = item.badge(now: now) {
            Chip(badge.label, tone: badge.tone)
        }
    }

    private var time: some View {
        Text(item.dueAt, format: .dateTime.hour().minute())
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }
}

struct MissingList: View {
    let items: [MissingItem]
    let showCourse: Bool
    let colors: CoursePalette

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At the accessibility text sizes nothing is cut short: rows grow instead.
        let lines: Int? = typeSize.isAccessibilitySize ? nil : 1
        if items.isEmpty {
            EmptyText("Nothing missing. Nice.")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items) { item in
                    LinkRow(url: item.url) {
                        HStack(alignment: lines == nil ? .firstTextBaseline : .center, spacing: 10) {
                            CourseDot(color: colors(item.courseID)).alignedToFirstLine()
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title).fontWeight(.medium).lineLimit(lines)
                                Text(meta(item)).font(.caption).foregroundStyle(.secondary).lineLimit(lines)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }

    private func meta(_ item: MissingItem) -> String {
        let due = item.dueAt.map { "was due \(Format.shortDate($0))" } ?? "no due date"
        return [showCourse ? item.courseName : nil, due, Format.points(item.points)].compactMap { $0 }.joined(separator: " · ")
    }
}

struct AnnouncementList: View {
    let items: [Announcement]
    let now: Date
    let showCourse: Bool
    let colors: CoursePalette

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At the accessibility text sizes nothing is cut short: rows grow instead.
        let lines: Int? = typeSize.isAccessibilitySize ? nil : 1
        if items.isEmpty {
            EmptyText("No announcements in the last two weeks.")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items) { item in
                    // A course's announcement opens on its own page; one without a course opens in Canvas.
                    if let courseID = item.courseID {
                        NavigationRow(route: .announcement(courseID: courseID, announcementID: item.id)) { row(item, lines: lines) }
                    } else {
                        LinkRow(url: item.url) { row(item, lines: lines) }
                    }
                }
            }
        }
    }

    private func row(_ item: Announcement, lines: Int?) -> some View {
        HStack(alignment: lines == nil ? .firstTextBaseline : .top, spacing: 10) {
            CourseDot(color: colors(item.courseID)).alignedToFirstLine().padding(.top, lines == nil ? 0 : 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).fontWeight(.medium).lineLimit(lines)
                Text(meta(item)).font(.caption).foregroundStyle(.secondary).lineLimit(lines)
                if !item.snippet.isEmpty {
                    Text(item.snippet)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(lines == nil ? 4 : 2) // a preview, so still cut short
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func meta(_ item: Announcement) -> String {
        [
            showCourse && !item.courseName.isEmpty ? item.courseName : nil,
            item.author,
            item.postedAt.map { Format.relative($0, now: now) }
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }
}

/// A list row that opens its link in the browser (or the Canvas app), with a highlight
/// on hover and press. Rows without a link, like your own to-dos, are plain.
struct LinkRow<Content: View>: View {
    let url: URL?
    /// What VoiceOver says the row does.
    var hint = "Opens in Canvas"
    @ViewBuilder let content: Content

    @Environment(\.openURL) private var openURL
    @State private var isHovering = false

    var body: some View {
        if let url {
            Button {
                openURL(url)
            } label: {
                padded.contentShape(Rectangle())
            }
            .buttonStyle(RowButtonStyle(isHovering: isHovering))
            .onHover { isHovering = $0 }
            .accessibilityHint(hint)
        } else {
            padded.accessibilityElement(children: .combine)
        }
    }

    private var padded: some View {
        content.padding(.horizontal, 6).padding(.vertical, 8)
    }
}

/// A list row that opens one of the app's own pages, with the same highlight as `LinkRow`.
struct NavigationRow<Content: View>: View {
    let route: Route
    @ViewBuilder let content: Content

    @State private var isHovering = false

    var body: some View {
        NavigationLink(value: route) {
            content.padding(.horizontal, 6).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle(isHovering: isHovering))
        .onHover { isHovering = $0 }
    }
}

private struct RowButtonStyle: ButtonStyle {
    let isHovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Color.secondary.opacity(configuration.isPressed ? 0.16 : isHovering ? 0.08 : 0),
                in: RoundedRectangle(cornerRadius: 8)
            )
    }
}

private extension CourseDot {
    /// In a row aligned on the first line of text, sits the dot beside that line instead of on
    /// its baseline. Has no effect in a centered row.
    func alignedToFirstLine() -> some View {
        alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
    }
}
