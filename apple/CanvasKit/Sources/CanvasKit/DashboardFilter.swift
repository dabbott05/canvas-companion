import Foundation

/// Which courses the dashboard is showing. Ported from the course filtering in
/// src/renderer/src/Dashboard.tsx.
public struct DashboardFilter: Sendable, Equatable {
    /// Show every active course, not only the starred (or current) ones.
    public var showAllCourses: Bool
    /// The course picked by tapping its card, so everything else is about that course.
    public var selectedCourseID: Int?

    public init(showAllCourses: Bool = false, selectedCourseID: Int? = nil) {
        self.showAllCourses = showAllCourses
        self.selectedCourseID = selectedCourseID
    }
}

/// The dashboard's data narrowed to what the filter shows.
public struct FilteredDashboard: Sendable, Equatable {
    /// The course cards to show. With "show all", the ones shown by default come first.
    public let courses: [CourseSummary]
    /// How many courses are left out unless you show all of them.
    public let hiddenCourseCount: Int
    /// The picked course, if it's one of the cards on screen.
    public let selectedCourse: CourseSummary?
    public let due: [DueItem]
    public let missing: [MissingItem]
    public let announcements: [Announcement]
    /// The top stat. Uses the same rule as each course card's count, so the cards add up to it.
    public let dueThisWeek: Int
}

extension DashboardData {
    public func filtered(by filter: DashboardFilter, now: Date, calendar: Calendar = .current) -> FilteredDashboard {
        let visible = filter.showAllCourses
            ? courses.sorted { $0.shownByDefault && !$1.shownByDefault }
            : courses.filter(\.shownByDefault)
        let visibleIDs = Set(visible.map(\.id))
        let selectedID = filter.selectedCourseID.flatMap { visibleIDs.contains($0) ? $0 : nil }

        // Items with no course (your own to-dos) always show, unless you've picked a course.
        func inView(_ courseID: Int?) -> Bool {
            if let selectedID { return courseID == selectedID }
            return courseID.map(visibleIDs.contains) ?? true
        }

        let due = due.filter { inView($0.courseID) }
        return FilteredDashboard(
            courses: visible,
            hiddenCourseCount: courses.count { !$0.shownByDefault },
            selectedCourse: visible.first { $0.id == selectedID },
            due: due,
            missing: missing.filter { inView($0.courseID) },
            announcements: announcements.filter { inView($0.courseID) },
            dueThisWeek: due.count { $0.isDueThisWeek(now: now, calendar: calendar) }
        )
    }
}
