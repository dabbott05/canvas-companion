import Foundation

// Pulls everything the dashboard needs from Canvas and shapes it for the screen.
// Ported from src/main/dashboard.ts.

/// Settings for building the dashboard. The defaults match the TypeScript app.
public struct DashboardOptions: Sendable {
    public var now: Date
    /// Decides where days start, for "today" and the 7-day count.
    public var calendar: Calendar
    /// How far ahead "Coming up" looks.
    public var dueWindowDays: Int
    /// How far back announcements go.
    public var announcementDays: Int

    public init(now: Date = .now, calendar: Calendar = .current, dueWindowDays: Int = 14, announcementDays: Int = 14) {
        self.now = now
        self.calendar = calendar
        self.dueWindowDays = dueWindowDays
        self.announcementDays = announcementDays
    }
}

extension CanvasClient {
    /// Everything the dashboard shows. Your profile and course list must load; each other
    /// section falls back to empty with a warning, so one failure doesn't hide the rest.
    /// If the task is cancelled, it throws `CanvasError.cancelled` instead of returning a
    /// half-loaded dashboard.
    public func dashboard(options: DashboardOptions = .init()) async throws(CanvasError) -> DashboardData {
        do {
            return try await DashboardBuilder(client: self, options: options).build()
        } catch let error as CanvasError {
            throw error
        } catch is CancellationError {
            throw .cancelled
        } catch {
            throw CanvasError("The dashboard couldn't be loaded: \(error.localizedDescription)")
        }
    }
}

private let kindByType: [String: ItemKind] = [
    "assignment": .assignment,
    "quiz": .quiz,
    "discussion_topic": .discussion,
    "wiki_page": .page,
    "calendar_event": .event,
    "planner_note": .note,
    "assessment_request": .peerReview
]

struct DashboardBuilder: Sendable {
    let client: CanvasClient
    let options: DashboardOptions

    func build() async throws -> DashboardData {
        let now = options.now
        let calendar = options.calendar

        async let user = client.currentUser()
        async let fetchedCourses: [RawCourse] = client.getAll("/api/v1/courses", query: [
            URLQueryItem(name: "enrollment_state", value: "active"),
            URLQueryItem(name: "enrollment_type", value: "student")
        ] + repeated("include[]", ["total_scores", "term", "syllabus_body", "favorites"]))
        async let fetchedColors = soft("Course colors", RawColors()) {
            try await client.get("/api/v1/users/self/colors")
        }

        let courses = try await fetchedCourses.filter { $0.accessRestrictedByDate != true && !($0.name ?? "").isEmpty }
        let courseIDs = Set(courses.map(\.id))
        let courseNames = Dictionary(
            courses.map { ($0.id, $0.name ?? $0.courseCode ?? "Course \($0.id)") },
            uniquingKeysWith: { first, _ in first }
        )

        let startOfToday = calendar.startOfDay(for: now)
        let dueEnd = calendar.date(byAdding: .day, value: options.dueWindowDays, to: startOfToday) ?? startOfToday
        let announcementsStart = now.addingTimeInterval(-Double(options.announcementDays) * 86_400)
        let announcementsEnd = now.addingTimeInterval(86_400)
        let utcDay = Date.ISO8601FormatStyle().year().month().day()

        async let fetchedPlanner = soft("Upcoming work", [RawPlannerItem]()) {
            try await client.getAll("/api/v1/planner/items", query: [
                URLQueryItem(name: "start_date", value: startOfToday.formatted(.iso8601)),
                URLQueryItem(name: "end_date", value: dueEnd.formatted(.iso8601))
            ])
        }
        async let fetchedMissing = soft("Missing work", [RawMissing]()) {
            try await client.getAll("/api/v1/users/self/missing_submissions", query: [
                URLQueryItem(name: "filter[]", value: "submittable"),
                URLQueryItem(name: "include[]", value: "planner_overrides")
            ])
        }
        async let fetchedAnnouncements: ([RawAnnouncement], String?) = courses.isEmpty
            ? ([RawAnnouncement](), nil)
            : soft("Announcements", [RawAnnouncement]()) {
                try await client.getAll("/api/v1/announcements", query: repeated("context_codes[]", courses.map { "course_\($0.id)" }) + [
                    URLQueryItem(name: "start_date", value: announcementsStart.formatted(utcDay)),
                    URLQueryItem(name: "end_date", value: announcementsEnd.formatted(utcDay))
                ])
            }
        async let fetchedGroups = mapLimit(courses, limit: 4) { course in
            try await soft("Grade categories for \(courseNames[course.id] ?? "a course")", [RawGroup]()) {
                try await client.getAll("/api/v1/courses/\(course.id)/assignment_groups")
            }
        }

        let (colors, colorsWarning) = try await fetchedColors
        let (planner, plannerWarning) = try await fetchedPlanner
        let (rawMissing, missingWarning) = try await fetchedMissing
        let (rawAnnouncements, announcementsWarning) = try await fetchedAnnouncements
        let groupResults = try await fetchedGroups
        let groupWarnings = groupResults.compactMap { $0.1 }
        let warnings = [colorsWarning, plannerWarning, missingWarning, announcementsWarning].compactMap { $0 } + groupWarnings

        let due: [DueItem] = planner
            .compactMap { item -> DueItem? in
                guard item.plannableType != "announcement" else { return nil }
                if let courseID = item.courseId, !courseIDs.contains(courseID) { return nil }
                let p = item.plannable
                guard let dueAt = [p?.dueAt, p?.todoDate, p?.startAt, item.plannableDate].lazy.compactMap(parseCanvasDate).first
                else { return nil }
                let submissions = item.submissions?.value
                return DueItem(
                    id: "\(item.plannableType)-\(item.plannableId)",
                    kind: kindByType[item.plannableType] ?? .other,
                    title: p?.title ?? p?.name ?? "Untitled",
                    courseID: item.courseId,
                    courseName: item.courseId.flatMap { courseNames[$0] } ?? item.contextName ?? "Personal",
                    dueAt: dueAt,
                    points: p?.pointsPossible,
                    url: absolute(item.htmlUrl),
                    status: ItemStatus(
                        submitted: submissions?.submitted ?? false,
                        graded: submissions?.graded ?? false,
                        late: submissions?.late ?? false,
                        missing: submissions?.missing ?? false,
                        excused: submissions?.excused ?? false,
                        markedDone: item.plannerOverride?.markedComplete ?? false
                    )
                )
            }
            .sorted { $0.dueAt < $1.dueAt }

        let missing = sortedNewestFirst(
            rawMissing
                .filter { courseIDs.contains($0.courseId) && $0.plannerOverride?.markedComplete != true }
                .map { item in
                    MissingItem(
                        id: item.id,
                        title: item.name,
                        courseID: item.courseId,
                        courseName: courseNames[item.courseId] ?? "Course \(item.courseId)",
                        dueAt: parseCanvasDate(item.dueAt),
                        points: item.pointsPossible,
                        url: absolute(item.htmlUrl) ?? client.baseURL.appending(path: "courses/\(item.courseId)")
                    )
                },
            by: { $0.dueAt }
        )

        let announcements = sortedNewestFirst(
            rawAnnouncements.map { item in
                let courseID = item.contextCode?.wholeMatch(of: /course_(\d+)/).flatMap { Int($0.output.1) }
                return client.announcement(from: item, courseID: courseID, courseName: courseID.flatMap { courseNames[$0] } ?? "")
            },
            by: { $0.postedAt }
        )
        .prefix(20)

        // Which courses to show by default: the ones starred in Canvas (what the Canvas dashboard
        // shows). With no stars, or every course starred, fall back to courses that haven't ended,
        // since Canvas often leaves old courses "active".
        let starredCount = courses.count { $0.isFavorite == true }
        let selection: CourseSelection = starredCount > 0 && starredCount < courses.count ? .starred : .current
        func hasEnded(_ course: RawCourse) -> Bool {
            let end = course.restrictEnrollmentsToCourseDates == true ? course.endAt : (course.term?.endAt ?? course.endAt)
            return parseCanvasDate(end).map { $0 < now } ?? false
        }

        func summary(of course: RawCourse, groups rawGroups: [RawGroup]) -> CourseSummary {
            let ended = hasEnded(course)
            let enrollment = course.enrollments?.first { $0.type == "student" } ?? course.enrollments?.first
            let groups: [GradeGroup] = rawGroups
                .sorted { ($0.position ?? 0) < ($1.position ?? 0) }
                .map { GradeGroup(name: $0.name, weight: $0.groupWeight, dropLowest: $0.rules?.dropLowest ?? 0, dropHighest: $0.rules?.dropHighest ?? 0) }
            let dueThisWeek = due.count { $0.courseID == course.id && $0.isDueThisWeek(now: now, calendar: calendar) }
            let missingCount = missing.count { $0.courseID == course.id }
            let starred = course.isFavorite ?? false
            return CourseSummary(
                id: course.id,
                name: course.name ?? "Course \(course.id)",
                code: course.courseCode ?? "",
                term: course.term?.name,
                color: colors.customColors?["course_\(course.id)"],
                url: client.baseURL.appending(path: "courses/\(course.id)"),
                score: enrollment?.computedCurrentScore,
                grade: enrollment?.computedCurrentGrade,
                gradesHidden: course.hideFinalGrades ?? false,
                weighted: course.applyAssignmentGroupWeights ?? false,
                groups: groups,
                syllabus: classifySyllabus(course.syllabusBody),
                dueThisWeek: dueThisWeek,
                missingCount: missingCount,
                starred: starred,
                ended: ended,
                shownByDefault: selection == .starred ? starred : !ended
            )
        }

        let summaries = zip(courses, groupResults)
            .map { course, result in summary(of: course, groups: result.0) }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }

        return DashboardData(
            userName: try await user.displayName,
            baseURL: client.baseURL,
            fetchedAt: now,
            courses: summaries,
            courseSelection: selection,
            due: due,
            missing: missing,
            announcements: Array(announcements),
            warnings: warnings
        )
    }

    /// Runs an optional section. On failure it returns the fallback and a warning to show.
    /// Being cancelled isn't a failure: that's passed on, so a cancelled refresh can't replace
    /// a good dashboard with empty sections.
    private func soft<T: Sendable>(
        _ label: String,
        _ fallback: T,
        _ work: @Sendable () async throws -> T
    ) async throws(CanvasError) -> (T, String?) {
        do {
            return (try await work(), nil)
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? CanvasError)?.isCancelled == true {
                throw .cancelled
            }
            let message = (error as? CanvasError)?.message ?? error.localizedDescription
            return (fallback, "\(label): \(message)")
        }
    }

    private func absolute(_ href: String?) -> URL? { canvasLink(href, on: client.baseURL) }
}

extension CanvasClient {
    func announcement(from raw: RawAnnouncement, courseID: Int?, courseName: String) -> Announcement {
        Announcement(
            id: raw.id,
            title: raw.title,
            courseID: courseID,
            courseName: courseName,
            postedAt: parseCanvasDate(raw.postedAt),
            author: raw.author?.displayName ?? raw.userName,
            snippet: truncate(stripHTML(raw.message), to: 220),
            url: canvasLink(raw.htmlUrl, on: baseURL) ?? baseURL
        )
    }
}

/// A link from Canvas as a full web address, or nil if it isn't one. Links without a site are on `baseURL`.
func canvasLink(_ href: String?, on baseURL: URL) -> URL? {
    guard let href, !href.isEmpty,
          let url = URL(string: href, relativeTo: baseURL)?.absoluteURL,
          let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http"
    else { return nil }
    return url
}

/// The same query parameter once per value, like Canvas's `include[]=a&include[]=b`.
private func repeated(_ name: String, _ values: [String]) -> [URLQueryItem] {
    values.map { URLQueryItem(name: name, value: $0) }
}

/// How the syllabus shows up: written on the Syllabus page, a link to a file, or missing.
func classifySyllabus(_ html: String?) -> SyllabusKind {
    guard let html, !html.isEmpty else { return .none }
    let text = stripHTML(html)
    let linksToFile = html.contains(
        /\/files\/\d+|\.(pdf|docx?)\b/.ignoresCase().wordBoundaryKind(.simple).matchingSemantics(.unicodeScalar)
    )
    if text.count >= 300 { return .text }
    if linksToFile { return .file }
    return text.isEmpty ? .none : .text
}

/// Like mapping every item concurrently, but with at most `limit` running at once. Keeps the order.
/// If one throws, the rest are cancelled and the error is passed on.
func mapLimit<T: Sendable, R: Sendable>(
    _ items: [T],
    limit: Int,
    _ transform: @escaping @Sendable (T) async throws -> R
) async throws -> [R] {
    try await withThrowingTaskGroup(of: (Int, R).self) { group in
        var results = [R?](repeating: nil, count: items.count)
        var next = 0
        func startNext() {
            guard next < items.count else { return }
            let index = next
            next += 1
            group.addTask { (index, try await transform(items[index])) }
        }
        for _ in 0..<min(limit, items.count) { startNext() }
        while let (index, result) = try await group.next() {
            results[index] = result
            startNext()
        }
        return results.map { $0! }
    }
}
