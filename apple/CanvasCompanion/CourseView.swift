import CanvasKit
import SwiftUI

/// One course: its grade, what's next, the latest announcement, who teaches it, and its
/// sections in Canvas. Sections open in Canvas until the app has its own pages for them.
struct CourseView: View {
    @Environment(AppModel.self) private var model
    let courseID: Int

    var body: some View {
        if let data = model.dashboard, let course = data.courses.first(where: { $0.id == courseID }) {
            if let page = model.coursePage(for: course) {
                CourseOverview(data: data, course: course, page: page)
            } else {
                ContentUnavailableView(
                    "Couldn't open this course",
                    systemImage: "key.slash",
                    description: Text("Your saved Canvas connection couldn't be read. Go back and refresh.")
                )
            }
        } else {
            ContentUnavailableView(
                "Course not found",
                systemImage: "questionmark.folder",
                description: Text("This course is no longer in your Canvas course list.")
            )
        }
    }
}

private struct CourseOverview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    let data: DashboardData
    let course: CourseSummary
    let page: CoursePage

    @State private var width: CGFloat = 0
    /// Wide enough for every section's icon, so their labels line up.
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28

    /// Two columns on iPad and Mac, unless the text is very large.
    private var isWide: Bool { width >= 700 && !typeSize.isAccessibilitySize }
    private var padding: CGFloat { isWide ? 24 : 16 }
    private var isBusy: Bool { model.isRefreshing || page.isLoading }

    var body: some View {
        let colors = CoursePalette(data.courses)
        // Moves finished deadlines out of "Up next" as time passes.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    banner
                    header(color: colors(course.id))
                    if isWide {
                        HStack(alignment: .top, spacing: 20) {
                            VStack(spacing: 20) { upNext(now: context.date, colors: colors); announcement(now: context.date, colors: colors) }
                            VStack(spacing: 20) { teachers; sections }
                        }
                    } else {
                        upNext(now: context.date, colors: colors)
                        announcement(now: context.date, colors: colors)
                        teachers
                        sections
                    }
                }
                .padding(padding)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Palette.page)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle(course.code.isEmpty ? course.name : course.code)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.refresh(page) } }
                        .keyboardShortcut("r")
                }
                Button("Open in Canvas", systemImage: "arrow.up.right.square") { openURL(course.url) }
            }
        }
        // In their own tasks, so leaving the page or letting go of the pull doesn't cut them short.
        .refreshable { await Task { await model.refresh(page) }.value }
        .task { await Task { await model.open(page) }.value }
    }

    @ViewBuilder
    private var banner: some View {
        if model.isOffline || page.error?.isUnreachable == true {
            Banner(tone: .warn, systemImage: "wifi.slash") {
                Text("**Offline.** Couldn't reach Canvas, so some of this may be missing or out of date.")
            }
        } else if let message = page.error?.message ?? model.refreshError {
            Banner(tone: .danger) { Text("Some of this didn't load: \(message)") }
        }
    }

    private func header(color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                // The code, unless the name already has it; then the term.
                let details = [course.name.contains(course.code) ? "" : course.code, course.term ?? ""].filter { !$0.isEmpty }
                if !details.isEmpty {
                    Text(details.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                }
                Text(course.name).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            }
            if let score = course.score {
                // The letter goes under the score when both don't fit on one line.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { scoreText(score); letterBadge(color: color) }
                    VStack(alignment: .leading, spacing: 4) { scoreText(score); letterBadge(color: color) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Current grade")
                .accessibilityValue([Format.score(score), course.grade].compactMap { $0 }.joined(separator: ", "))
            } else {
                Text(course.gradesHidden ? "Grade hidden by instructor" : "No grades yet").foregroundStyle(.secondary)
            }
        }
        .padding(EdgeInsets(top: 16, leading: 21, bottom: 16, trailing: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .leading) { Rectangle().fill(color).frame(width: 5) }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .cardBackground()
    }

    private func scoreText(_ score: Double) -> some View {
        Text(Format.score(score)).font(.title.weight(.semibold).monospacedDigit())
    }

    @ViewBuilder
    private func letterBadge(color: Color) -> some View {
        if let letter = course.grade {
            Text(letter)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 1)
                .foregroundStyle(color.mix(with: .primary, by: 0.3))
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private func upNext(now: Date, colors: CoursePalette) -> some View {
        Panel(title: "Up next", subtitle: "Next 14 days") {
            DueList(items: data.upNext(courseID: course.id, now: now), now: now, showCourse: false, compact: true, colors: colors)
        }
    }

    private func announcement(now: Date, colors: CoursePalette) -> some View {
        Panel(title: "Latest announcement") {
            loaded(page.latestAnnouncement) { latest in
                if let latest {
                    AnnouncementList(items: [latest], now: now, showCourse: false, colors: colors)
                } else {
                    EmptyText("No announcements yet.")
                }
            }
        }
    }

    private var teachers: some View {
        Panel(title: "Instructors") {
            loaded(page.teachers) { teachers in
                if teachers.isEmpty {
                    EmptyText("No instructors listed in Canvas.")
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(teachers) { teacher in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(teacher.name).fontWeight(.medium)
                                Text(teacher.role == .instructor ? "Instructor" : "Teaching assistant")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private var sections: some View {
        Panel(title: "Sections") {
            loaded(page.tabs) { tabs in
                if tabs.isEmpty {
                    EmptyText("This course has no sections turned on.")
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(tabs) { tab in
                            // Sections the app has pages for open here; the rest open in Canvas.
                            if let route = tab.route(courseID: course.id) {
                                NavigationRow(route: route) { tabLabel(tab, trailingImage: "chevron.right") }
                            } else {
                                LinkRow(url: tab.url, hint: "Opens in your browser") { tabLabel(tab, trailingImage: "arrow.up.right") }
                            }
                        }
                    }
                }
            }
        }
    }

    private func tabLabel(_ tab: CourseTab, trailingImage: String) -> some View {
        HStack(spacing: 10) {
            // No icons at the accessibility text sizes: they'd leave so little room
            // that names like "Assignments" split across lines.
            if !typeSize.isAccessibilitySize {
                Image(systemName: tab.systemImage).foregroundStyle(.secondary).frame(width: iconWidth).accessibilityHidden(true)
            }
            Text(tab.label)
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize {
                Image(systemName: trailingImage).font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
        }
    }

    /// A part of the page, or why it isn't there. What went wrong is in the banner at the top.
    @ViewBuilder
    private func loaded<Value, Content: View>(_ part: CoursePart<Value>, @ViewBuilder content: (Value) -> Content) -> some View {
        if let value = part.value {
            content(value)
        } else if part.isUnavailable {
            EmptyText("Not available for this course.")
        } else if part.error != nil {
            EmptyText("Couldn't load this.")
        } else {
            ProgressView().controlSize(.small).padding(.horizontal, 6).padding(.vertical, 8)
        }
    }
}

private extension CourseTab {
    /// The app's own page for this section, if it has one.
    func route(courseID: Int) -> Route? {
        switch id {
        case "announcements": .announcements(courseID: courseID)
        case "assignments": .assignments(courseID: courseID)
        case "grades": .grades(courseID: courseID)
        case "syllabus": .syllabus(courseID: courseID)
        case "modules": .modules(courseID: courseID)
        case "pages": .pages(courseID: courseID)
        case "files": .files(courseID: courseID, folderID: nil)
        default: nil
        }
    }

    var systemImage: String {
        switch id {
        case "announcements": "megaphone"
        case "assignments": "pencil.and.list.clipboard"
        case "discussions": "bubble.left.and.bubble.right"
        case "files": "folder"
        case "grades": "chart.bar"
        case "modules": "square.stack.3d.up"
        case "pages": "doc.text"
        case "people": "person.2"
        case "quizzes": "checklist"
        case "syllabus": "list.bullet.rectangle"
        default: "link"
        }
    }
}

#if DEBUG
#Preview("Course") {
    @Previewable @State var model = AppModel(store: InMemoryCredentialStore(), cache: nil)
    NavigationStack {
        if let sample = DashboardData.preview, let course = sample.courses.first,
           let client = try? CanvasClient(baseURL: "http://127.0.0.1:4010", token: "mock-token") {
            // Run `npm run mock:canvas` to fill in the parts that load from Canvas.
            CourseOverview(data: sample, course: course, page: CoursePage(courseID: course.id, courseName: course.name, client: client))
        } else {
            ContentUnavailableView("No sample data", systemImage: "doc.questionmark", description: Text(DashboardData.previewMissingHelp))
        }
    }
    .environment(model)
}
#endif
