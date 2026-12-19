import Foundation

// What the course page shows on top of the dashboard's data: the course's own navigation,
// its instructors and TAs, and its latest announcement. The name, term, grade and what's due
// are already in DashboardData.

/// One entry in the course's navigation in Canvas, like "Modules" or a tool the school added.
public struct CourseTab: Sendable, Hashable, Identifiable {
    /// Canvas's name for the section ("assignments", "context_external_tool_4"). It stays the
    /// same when an instructor renames the tab, so use this to recognize one, not the label.
    public let id: String
    public let label: String
    public let url: URL
}

/// Someone who teaches the course.
public struct CourseTeacher: Sendable, Hashable, Identifiable {
    public enum Role: Sendable, Hashable {
        case instructor, assistant
    }

    public let id: Int
    public let name: String
    public let role: Role
}

extension CanvasClient {
    /// The sections this course has turned on, in the order Canvas shows them. The ones an
    /// instructor hid are left out, and so is Home, since the course page takes its place.
    public func courseTabs(courseID: Int) async throws(CanvasError) -> [CourseTab] {
        let tabs: [RawTab] = try await getAll("/api/v1/courses/\(courseID)/tabs")
        return tabs
            .filter { $0.id != "home" && $0.hidden != true && $0.visibility != "admins" && $0.visibility != "none" }
            .sorted { ($0.position ?? .max) < ($1.position ?? .max) }
            .compactMap { tab in
                guard let url = canvasLink(tab.htmlUrl, on: baseURL) else { return nil }
                return CourseTab(id: tab.id, label: tab.label, url: url)
            }
    }

    /// Instructors, then TAs, each in alphabetical order.
    public func courseTeachers(courseID: Int) async throws(CanvasError) -> [CourseTeacher] {
        let users: [RawCourseUser] = try await getAll("/api/v1/courses/\(courseID)/users", query: [
            URLQueryItem(name: "enrollment_type[]", value: "teacher"),
            URLQueryItem(name: "enrollment_type[]", value: "ta"),
            URLQueryItem(name: "include[]", value: "enrollments")
        ])
        let people = users.map { user in
            // Someone can be both, for example in different sections. Instructor wins.
            let types = Set((user.enrollments ?? []).compactMap(\.type))
            let isAssistant = types.contains("TaEnrollment") && !types.contains("TeacherEnrollment")
            return CourseTeacher(id: user.id, name: user.name, role: isAssistant ? .assistant : .instructor)
        }
        .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        return people.filter { $0.role == .instructor } + people.filter { $0.role == .assistant }
    }

    /// The course's most recent announcement from the last 5 years, or nil if it has none.
    public func latestAnnouncement(courseID: Int, courseName: String, now: Date = .now) async throws(CanvasError) -> Announcement? {
        let day = Date.ISO8601FormatStyle().year().month().day()
        let found: [RawAnnouncement] = try await getAll("/api/v1/announcements", query: [
            URLQueryItem(name: "context_codes[]", value: "course_\(courseID)"),
            URLQueryItem(name: "latest_only", value: "true"),
            // Canvas only looks at the last 14 days unless it's given dates.
            URLQueryItem(name: "start_date", value: now.addingTimeInterval(-5 * 365 * 86_400).formatted(day)),
            URLQueryItem(name: "end_date", value: now.addingTimeInterval(86_400).formatted(day))
        ])
        let announcements = found.map { announcement(from: $0, courseID: courseID, courseName: courseName) }
        return sortedNewestFirst(announcements, by: { $0.postedAt }).first
    }
}

extension DashboardData {
    /// The course's next few things to do: still open, and not past due.
    public func upNext(courseID: Int, now: Date, limit: Int = 3) -> [DueItem] {
        Array(due.filter { $0.courseID == courseID && $0.isOpen && $0.dueAt >= now }.prefix(limit))
    }
}
