import CanvasKit
import SwiftUI

/// Every course, what's due, what's missing, and recent announcements in one place.
/// Ported from src/renderer/src/Dashboard.tsx. Wide windows (iPad, Mac) get a course grid and
/// two columns; an iPhone gets one column with the courses in a row you swipe through.
struct DashboardView: View {
    @Environment(AppModel.self) private var model
    let data: DashboardData
    let openCourse: (Int) -> Void

    @AppStorage("showAllCourses") private var showAllCourses = false
    @State private var selectedCourseID: Int?
    @State private var showingSettings = false
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The accessibility text sizes: one column everywhere, with nothing side by side that
    /// would squeeze words into a few letters a line.
    private var isLargeText: Bool { typeSize.isAccessibilitySize }
    private var isWide: Bool { width >= 820 && !isLargeText }
    private var padding: CGFloat { isWide ? 24 : 16 }

    var body: some View {
        // Refreshes "Synced … ago", "Due soon" and the day labels as time passes.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            content(now: context.date)
        }
        .background(Palette.page)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // In its own task, because SwiftUI can cancel the pull's own task partway through.
        // On iPhone that cut every pull to refresh short.
        .refreshable { await Task { await model.refresh() }.value }
        .navigationTitle("Hi, \(data.userName)")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if model.isRefreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                        .keyboardShortcut("r")
                }
                Button("Settings", systemImage: "gearshape") { showingSettings = true }
            }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(isPresented: $showingSettings)
        }
    }

    private func content(now: Date) -> some View {
        let view = data.filtered(by: DashboardFilter(showAllCourses: showAllCourses, selectedCourseID: selectedCourseID), now: now)
        let colors = CoursePalette(data.courses)
        let showCourse = view.selectedCourse == nil

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(model.isRefreshing ? "Syncing with Canvas…" : "Synced \(Format.relative(data.fetchedAt, now: now))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, -8)

                banners
                stats(view, colors: colors)
                courses(view, colors: colors)

                let comingUp = Panel(title: "Coming up", subtitle: "Next 14 days") {
                    DueList(items: view.due, now: now, showCourse: showCourse, compact: !isWide, colors: colors)
                }
                let missing = Panel(title: "Missing") {
                    MissingList(items: view.missing, showCourse: showCourse, colors: colors)
                }
                let announcements = Panel(title: "Announcements") {
                    AnnouncementList(items: view.announcements, now: now, showCourse: showCourse, colors: colors)
                }
                if isWide {
                    // Coming up gets the wider column, like the desktop app (1.35 : 1).
                    let columns = max(min(width, 1500) - padding * 2 - 20, 0)
                    HStack(alignment: .top, spacing: 20) {
                        comingUp.frame(width: columns * 1.35 / 2.35)
                        VStack(spacing: 20) { missing; announcements }
                    }
                } else {
                    comingUp
                    missing
                    announcements
                }
            }
            .padding(padding)
            .frame(maxWidth: 1500)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var banners: some View {
        if model.isOffline {
            Banner(tone: .warn, systemImage: "wifi.slash") { Text("**Offline.** Couldn't reach Canvas, so this is your dashboard from the last sync.") }
        } else if let error = model.refreshError {
            Banner(tone: .danger) { Text("Couldn't refresh: \(error)") }
        }
        if !data.warnings.isEmpty {
            Banner(tone: .warn) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Some things didn't load:")
                    ForEach(data.warnings, id: \.self) { Text("• \($0)") }
                }
            }
        }
    }

    @ViewBuilder
    private func stats(_ view: FilteredDashboard, colors: CoursePalette) -> some View {
        let layout = isLargeText ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: isWide ? 12 : 8))
        let tiles = layout {
            StatTile(value: view.dueThisWeek, label: "due in the next 7 days", tone: view.dueThisWeek > 0 ? .accent : nil, compact: !isWide, inline: isLargeText)
            StatTile(value: view.missing.count, label: "missing", tone: view.missing.isEmpty ? nil : .danger, compact: !isWide, inline: isLargeText)
            StatTile(value: view.announcements.count, label: "announcements, last 2 weeks", compact: !isWide, inline: isLargeText)
        }
        .fixedSize(horizontal: false, vertical: true) // the same height, even when a label wraps
        if let course = view.selectedCourse {
            let pill = Button {
                selectedCourseID = nil
            } label: {
                HStack(spacing: 8) {
                    CourseDot(color: colors(course.id))
                    Text("Showing \(course.code.isEmpty ? course.name : course.code)").lineLimit(isLargeText ? nil : 1)
                    Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .accessibilityHint("Shows all courses again")

            if isWide {
                HStack(spacing: 12) { tiles.frame(maxWidth: 640); Spacer(); pill }
            } else {
                VStack(alignment: .leading, spacing: 10) { tiles; pill }
            }
        } else {
            tiles.frame(maxWidth: isWide ? 640 : .infinity, alignment: .leading)
        }
    }

    private func courses(_ view: FilteredDashboard, colors: CoursePalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // On one line when it fits; otherwise the button goes underneath, so no word is split.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    coursesTitle
                    Spacer(minLength: 0)
                    showAllButton(view)
                }
                VStack(alignment: .leading, spacing: 8) {
                    coursesTitle
                    showAllButton(view)
                }
            }

            if data.courses.isEmpty {
                EmptyText("No active courses found for this account.")
            } else if view.courses.isEmpty {
                EmptyText("No courses to show. Star the ones you're taking in Canvas, or show all courses.")
            } else if isLargeText {
                VStack(spacing: 12) {
                    ForEach(view.courses) { card($0, view: view, colors: colors) }
                }
            } else if isWide {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], alignment: .leading, spacing: 14) {
                    ForEach(view.courses) { card($0, view: view, colors: colors) }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(view.courses) { card($0, view: view, colors: colors).frame(width: 280) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .contentMargins(.horizontal, padding, for: .scrollContent)
                .padding(.horizontal, -padding)
                .scrollClipDisabled()
            }

            if !view.courses.isEmpty {
                #if os(macOS)
                Text("Click a course to open it. Right-click it to show only its work here.").font(.caption).foregroundStyle(.secondary)
                #else
                Text("Tap a course to open it. Touch and hold it to show only its work here.").font(.caption).foregroundStyle(.secondary)
                #endif
            }
        }
    }

    /// "Courses" and which ones are showing, on one line when they fit.
    private var coursesTitle: some View {
        let subtitle = Text(showAllCourses ? "All active courses" : data.courseSelection == .starred ? "Starred in Canvas" : "Current courses")
            .font(.caption)
            .foregroundStyle(.secondary)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Courses").font(.title3.weight(.semibold))
                subtitle
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Courses").font(.title3.weight(.semibold))
                subtitle
            }
        }
    }

    @ViewBuilder
    private func showAllButton(_ view: FilteredDashboard) -> some View {
        if view.hiddenCourseCount > 0 {
            Button(showAllCourses
                ? (data.courseSelection == .starred ? "Show starred only" : "Show current only")
                : "Show all \(data.courses.count)"
            ) {
                withAnimation(.snappy) { showAllCourses.toggle() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func card(_ course: CourseSummary, view: FilteredDashboard, colors: CoursePalette) -> some View {
        let selectedID = view.selectedCourse?.id
        return CourseCard(
            course: course,
            color: colors(course.id),
            note: course.shownByDefault ? nil : course.ended ? "Ended" : data.courseSelection == .starred ? "Not starred" : nil,
            isSelected: selectedID == course.id,
            isDimmed: selectedID != nil && selectedID != course.id,
            onOpen: { openCourse(course.id) },
            onFilter: {
                withAnimation(.snappy) { selectedCourseID = selectedID == course.id ? nil : course.id }
            }
        )
    }
}

#if DEBUG
#Preview("Dashboard") {
    NavigationStack {
        if let sample = DashboardData.preview {
            DashboardView(data: sample, openCourse: { _ in })
        } else {
            ContentUnavailableView("No sample data", systemImage: "doc.questionmark", description: Text(DashboardData.previewMissingHelp))
        }
    }
    .environment(AppModel(store: InMemoryCredentialStore(), cache: nil))
}
#endif
