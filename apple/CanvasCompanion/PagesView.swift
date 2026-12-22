import CanvasKit
import SwiftUI

/// A course's pages, like Canvas's Pages list: the front page first, then by title, with a
/// search. Each page opens in the app.
struct PagesView: View {
    let courseID: Int

    @State private var query = ""

    var body: some View {
        CourseSubpage(
            courseID: courseID,
            title: "Pages",
            part: \.pages,
            isLoading: \.isLoadingPages,
            open: { await $0.openPages($1) },
            refresh: { await $0.refreshPages($1) },
            canvasURL: { $0.url.appending(path: "pages") }
        ) { course, _, pages in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                PageRows(courseID: course.id, pages: pages, now: context.date, query: query)
            }
        }
        .searchable(text: $query, prompt: "Search pages")
    }
}

private struct PageRows: View {
    let courseID: Int
    let pages: [WikiPageSummary]
    let now: Date
    let query: String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let words = query.split(separator: " ").map(String.init)
        let shown = pages.filter { page in words.allSatisfy { page.title.localizedStandardContains($0) } }
        if pages.isEmpty {
            EmptyText("This course has no pages.")
        } else if shown.isEmpty {
            EmptyText("No pages match \u{201C}\(query)\u{201D}.")
        } else {
            Panel(title: "All pages", subtitle: pages.count == 1 ? "1 page" : "\(pages.count) pages") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { page in
                        NavigationRow(route: .page(courseID: courseID, url: page.url)) { row(page) }
                    }
                }
            }
        }
    }

    private func row(_ page: WikiPageSummary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: page.lock != nil ? "lock" : page.isFrontPage ? "house" : "doc.text")
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(page.title).fontWeight(.medium).foregroundStyle(page.lock != nil ? .secondary : .primary)
                    if page.isFrontPage { Chip("Front page", tone: .accent) }
                }
                if let updated = page.updatedAt {
                    Text("Updated \(Format.dateAndTime(updated, now: now))").font(.caption).foregroundStyle(.secondary)
                }
                if let lock = page.lock { LockLine(lock: lock, now: now) }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One page, as the instructor wrote it in Canvas.
struct WikiPageView: View {
    let courseID: Int
    let url: String

    var body: some View {
        CourseSubpage(
            courseID: courseID,
            title: "Page",
            part: { $0.wikiPage(url) },
            isLoading: { $0.loadingWikiPages.contains(url) },
            open: { await $0.openWikiPage(url, in: $1) },
            refresh: { await $0.refreshWikiPage(url, in: $1) },
            canvasURL: { $0.url.appending(path: "pages").appending(path: url) }
        ) { course, _, page in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                WikiPageContent(course: course, page: page, now: context.date)
            }
        }
    }
}

private struct WikiPageContent: View {
    let course: CourseSummary
    let page: WikiPage
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(course.name).font(.subheadline).foregroundStyle(.secondary)
                Text(page.summary.title).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                if let updated = page.summary.updatedAt {
                    Text("Updated \(updated.formatted(date: .long, time: .shortened))").font(.callout).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            Divider()
            if let lock = page.summary.lock {
                VStack(alignment: .leading, spacing: 4) {
                    LockLine(lock: lock, now: now, font: .body)
                    Text("Canvas shows this page once it unlocks.").font(.callout).foregroundStyle(.secondary)
                }
            } else if page.body.isEmpty {
                Text("This page is empty.").foregroundStyle(.secondary)
            } else {
                RichTextView(text: page.body)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}
