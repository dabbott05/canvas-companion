import CanvasKit
import SwiftUI

/// A course's announcements, newest first, like Canvas's Announcements page, with a search.
/// Each one opens on its own page with the whole message.
struct AnnouncementsView: View {
    let courseID: Int

    @State private var query = ""

    var body: some View {
        CourseSubpage(
            courseID: courseID,
            title: "Announcements",
            part: \.announcements,
            isLoading: \.isLoadingAnnouncements,
            open: { await $0.openAnnouncements($1) },
            refresh: { await $0.refreshAnnouncements($1) },
            canvasURL: { $0.url.appending(path: "announcements") }
        ) { course, _, announcements in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                AnnouncementRows(courseID: course.id, announcements: announcements, now: context.date, query: query)
            }
        }
        .searchable(text: $query, prompt: "Search announcements")
    }
}

private struct AnnouncementRows: View {
    let courseID: Int
    let announcements: [CourseAnnouncement]
    let now: Date
    let query: String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let words = query.split(separator: " ").map(String.init)
        let shown = announcements.filter { announcement in
            let text = [announcement.title, announcement.author ?? "", announcement.message.plainText].joined(separator: " ")
            return words.allSatisfy { text.localizedStandardContains($0) }
        }
        if announcements.isEmpty {
            EmptyText("This course has no announcements.")
        } else if shown.isEmpty {
            EmptyText("No announcements match \u{201C}\(query)\u{201D}.")
        } else {
            let unread = announcements.count(where: \.isUnread)
            Panel(title: "Newest first", subtitle: unread > 0 ? "\(unread) unread in Canvas" : nil) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { announcement in
                        NavigationRow(route: .announcement(courseID: courseID, announcementID: announcement.id)) {
                            row(announcement)
                        }
                    }
                }
            }
        }
    }

    private func row(_ announcement: CourseAnnouncement) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(announcement.isUnread ? Color.accentColor : .clear)
                .frame(width: 8, height: 8)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 } // beside the title's first line
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(announcement.title).fontWeight(announcement.isUnread ? .semibold : .medium)
                Text(meta(announcement)).font(.caption).foregroundStyle(.secondary)
                if !announcement.preview.isEmpty {
                    Text(announcement.preview)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(announcement.isUnread ? "Unread" : "")
    }

    private func meta(_ announcement: CourseAnnouncement) -> String {
        [announcement.author, announcement.postedAt.map { Format.dateAndTime($0, now: now) }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

/// One announcement with its whole message and any attached files.
struct AnnouncementView: View {
    let courseID: Int
    let announcementID: Int

    var body: some View {
        CourseSubpage(
            courseID: courseID,
            title: "Announcement",
            part: \.announcements,
            isLoading: \.isLoadingAnnouncements,
            // A new announcement may not be in the list loaded earlier, so that loads again.
            open: { [announcementID] in await $0.openAnnouncement(announcementID, in: $1) },
            refresh: { await $0.refreshAnnouncements($1) },
            canvasURL: { $0.url.appending(path: "discussion_topics/\(announcementID)") }
        ) { course, _, announcements in
            if let announcement = announcements.first(where: { $0.id == announcementID }) {
                AnnouncementPage(course: course, announcement: announcement)
            } else {
                ContentUnavailableView(
                    "Announcement not found",
                    systemImage: "megaphone",
                    description: Text("It may have been deleted in Canvas.")
                )
            }
        }
    }
}

private struct AnnouncementPage: View {
    let course: CourseSummary
    let announcement: CourseAnnouncement

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(course.name).font(.subheadline).foregroundStyle(.secondary)
                    Text(announcement.title).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    if let meta = meta {
                        Text(meta).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                Divider()
                if announcement.message.isEmpty {
                    Text("This announcement has no message.").foregroundStyle(.secondary)
                } else {
                    RichTextView(text: announcement.message)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground()

            if !announcement.attachments.isEmpty {
                Panel(title: "Attachments") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(announcement.attachments) { file in
                            LinkRow(url: file.url, hint: "Opens in your browser") {
                                HStack(spacing: 10) {
                                    Image(systemName: "paperclip").foregroundStyle(.secondary).accessibilityHidden(true)
                                    Text(file.name)
                                    Spacer(minLength: 0)
                                    if let size = file.size {
                                        Text(Int64(size).formatted(.byteCount(style: .file))).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var meta: String? {
        let parts = [announcement.author, announcement.postedAt.map { $0.formatted(date: .long, time: .shortened) }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
