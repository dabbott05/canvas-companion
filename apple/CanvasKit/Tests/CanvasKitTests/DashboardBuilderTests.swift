import Foundation
import Synchronization
import Testing
@testable import CanvasKit

/// Wednesday, December 9 2026, at noon in Chicago.
let fixtureNow = isoDate("2026-12-09T18:00:00Z")

let chicago: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Chicago")!
    return calendar
}()

func isoDate(_ text: String) -> Date {
    try! Date(text, strategy: .iso8601)
}

/// A small Canvas with one of everything the dashboard has to handle, from the student's view.
struct DashboardFixture {
    /// Courses starred in Canvas.
    var starred: Set<Int> = [201, 202, 203]
    /// Paths that answer with a server error instead.
    var failing: Set<String> = ["/api/v1/courses/202/assignment_groups"]

    func reply(_ request: URLRequest) -> FakeCanvas.Reply {
        let url = request.url!
        let path = url.path()
        if failing.contains(path) {
            return .init(status: 500, body: #"{"errors":[{"message":"Internal error"}]}"#)
        }
        switch path {
        case "/api/v1/users/self":
            return .init(body: #"{"id": 1, "name": "Sample Student", "short_name": "Sam"}"#)
        case "/api/v1/users/self/colors":
            return .init(body: ##"{"custom_colors": {"course_201": "#2E7D32", "user_1": "#000000"}}"##)
        case "/api/v1/courses":
            // Two pages, so the builder has to follow the Link header.
            let page = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value
            let courses = courses()
            if page == "2" { return .init(body: "[\(courses[3...].joined(separator: ","))]") }
            let next = "<https://\(url.host()!)/api/v1/courses?page=2&per_page=100>; rel=\"next\""
            return .init(headers: ["Link": next], body: "[\(courses[..<3].joined(separator: ","))]")
        case "/api/v1/courses/201/assignment_groups":
            return .init(body: #"""
                [{"id": 2, "name": "Quizzes", "position": 2, "group_weight": 20, "rules": {"drop_lowest": 1}},
                 {"id": 1, "name": "Exams", "position": 1, "group_weight": 80, "rules": {}}]
                """#)
        case let groups where groups.hasSuffix("/assignment_groups"):
            return .init(body: "[]")
        case "/api/v1/planner/items":
            return .init(body: planner(host: url.host()!))
        case "/api/v1/users/self/missing_submissions":
            return .init(body: Self.missing)
        case "/api/v1/announcements":
            return .init(body: Self.announcements)
        default:
            return .init(status: 404, body: #"{"errors":[{"message":"not found"}]}"#)
        }
    }

    private func courses() -> [String] {
        let longSyllabus = String(repeating: "Grading is based on exams, quizzes and labs. ", count: 8)
        return [
            #"""
            {"id": 201, "name": "BIO 201: Cell Biology", "course_code": "BIO 201", "apply_assignment_group_weights": true,
             "syllabus_body": "<h2>Syllabus</h2><p>\#(longSyllabus)</p>", "term": {"name": "Fall 2026", "end_at": "2026-12-20T06:00:00Z"},
             "is_favorite": \#(starred.contains(201)),
             "enrollments": [{"type": "observer"}, {"type": "student", "computed_current_score": 88.42, "computed_current_grade": "B+"}]}
            """#,
            #"""
            {"id": 202, "name": "CHEM 110: General Chemistry", "course_code": "CHEM 110", "apply_assignment_group_weights": true,
             "syllabus_body": "<p>See the <a href=\"/courses/202/files/555/download\">syllabus PDF</a>.</p>",
             "term": {"name": "Fall 2026", "end_at": "2026-12-20T06:00:00Z"}, "is_favorite": \#(starred.contains(202)),
             "enrollments": [{"type": "student", "computed_current_score": 81.9, "computed_current_grade": "B-"}]}
            """#,
            #"""
            {"id": 203, "name": "ENGL 102: Writing & Argument", "course_code": "ENGL 102", "syllabus_body": null,
             "hide_final_grades": true, "is_favorite": \#(starred.contains(203)), "enrollments": [{"type": "student"}]}
            """#,
            #"{"id": 204, "access_restricted_by_date": true}"#,
            #"""
            {"id": 205, "name": "PSYC 101: Intro to Psychology", "course_code": "PSYC 101",
             "term": {"name": "Spring 2025", "end_at": "2025-05-15T05:00:00Z"}, "is_favorite": \#(starred.contains(205)), "enrollments": []}
            """#,
            // Its own dates override the (ended) term's.
            #"""
            {"id": 206, "name": "UNIV 100: First-Year Seminar", "course_code": "UNIV 100", "restrict_enrollments_to_course_dates": true,
             "end_at": "2027-01-15T06:00:00Z", "term": {"name": "Spring 2025", "end_at": "2025-05-15T05:00:00Z"},
             "is_favorite": \#(starred.contains(206))}
            """#
        ]
    }

    private func planner(host: String) -> String {
        #"""
        [
         {"plannable_id": 9001, "plannable_type": "assignment", "course_id": 201, "html_url": "/courses/201/assignments/9001",
          "plannable": {"title": "Lab Report 8", "due_at": "2026-12-09T23:59:00Z", "points_possible": 40}, "submissions": {"submitted": false}},
         {"plannable_id": "q-7", "plannable_type": "quiz", "course_id": 201, "html_url": "/courses/201/quizzes/7",
          "plannable": {"title": "Quiz 9", "due_at": "2026-12-16T05:59:00.000Z", "points_possible": 20}, "submissions": {}},
         {"plannable_id": 9003, "plannable_type": "assignment", "course_id": 201,
          "plannable": {"title": "Final Exam", "due_at": "2026-12-17T05:00:00Z"}, "submissions": {}},
         {"plannable_id": 9004, "plannable_type": "assignment", "course_id": 202, "html_url": "https://\#(host)/courses/202/assignments/9004",
          "plannable": {"title": "Problem Set 11", "due_at": "2026-12-10T05:59:00Z"}, "submissions": {"submitted": true, "late": true}},
         {"plannable_id": 9005, "plannable_type": "assessment_request", "course_id": 203, "html_url": "/courses/203/assignments/1/submissions/77",
          "plannable": {"title": "Peer review: Portfolio draft", "todo_date": "2026-12-10T23:00:00Z"}, "submissions": false},
         {"plannable_id": 9006, "plannable_type": "planner_note", "course_id": null,
          "plannable": {"title": "Email the TA", "todo_date": "2026-12-11T18:00:00Z"}, "submissions": false},
         {"plannable_id": 9007, "plannable_type": "announcement", "course_id": 201, "plannable_date": "2026-12-10T12:00:00Z",
          "plannable": {"title": "Announcement in the planner"}},
         {"plannable_id": 9008, "plannable_type": "assignment", "course_id": 999,
          "plannable": {"title": "Old course work", "due_at": "2026-12-10T12:00:00Z"}},
         {"plannable_id": 9009, "plannable_type": "calendar_event", "course_id": 206, "html_url": "/calendar?event_id=9009",
          "plannable": {"title": "Advising appointment", "start_at": "2026-12-12T20:00:00Z"}, "submissions": false},
         {"plannable_id": 9010, "plannable_type": "discussion_topic", "course_id": 203, "html_url": "javascript:alert(1)",
          "plannable_date": "2026-12-11T05:59:00Z", "plannable": {"title": "Post one question", "due_at": null},
          "planner_override": {"marked_complete": true}},
         {"plannable_id": 9011, "plannable_type": "wiki_page", "course_id": 203, "plannable": {"title": "No date at all"}},
         {"plannable_id": 9012, "plannable_type": "something_new", "course_id": 203,
          "plannable": {"name": "Named, not titled", "todo_date": "2026-12-13T18:00:00Z"}}
        ]
        """#
    }

    static let missing = #"""
        [
         {"id": 7005, "name": "Reading journal", "course_id": 203, "due_at": null, "points_possible": 15,
          "html_url": "/courses/203/assignments/7005"},
         {"id": 7001, "name": "Lab 9 Pre-lab", "course_id": 202, "due_at": "2026-12-06T14:00:00Z", "points_possible": 10, "html_url": ""},
         {"id": 7002, "name": "Quiz 7", "course_id": 201, "due_at": "2026-11-30T05:59:00Z", "html_url": "/courses/201/assignments/7002"},
         {"id": 7003, "name": "Marked done", "course_id": 201, "due_at": "2026-12-01T05:59:00Z", "html_url": "/x",
          "planner_override": {"marked_complete": true}},
         {"id": 7004, "name": "Old course essay", "course_id": 999, "due_at": "2026-10-01T05:59:00Z", "html_url": "/y"}
        ]
        """#

    static let announcements = #"""
        [
         {"id": 8003, "title": "No date yet", "context_code": "course_203", "posted_at": null,
          "html_url": "/courses/203/discussion_topics/8003", "message": null},
         {"id": 8001, "title": "Final exam review", "context_code": "course_201", "posted_at": "2026-12-08T21:20:00Z",
          "html_url": "/courses/201/discussion_topics/8001", "user_name": "Prof. Rivera",
          "message": "<p>We&rsquo;ll meet in Room 214 from 6&ndash;8pm. Bring questions on chapters 9&ndash;12; I&#39;ll go through last year&apos;s exam.</p>"},
         {"id": 8002, "title": "Lab 10 is cancelled", "context_code": "course_202", "posted_at": "2026-12-06T15:05:00Z",
          "html_url": "/courses/202/discussion_topics/8002", "user_name": "ignored", "author": {"display_name": "Dr. Okafor"},
          "message": "<p>Lab 10 won't meet.</p>"},
         {"id": 8004, "title": "Welcome", "context_code": "course_203", "posted_at": "2026-12-09T10:00:00Z",
          "html_url": "/courses/203/discussion_topics/8004", "author": {},
          "message": "<script>alert(1)</script>Hi&nbsp;there &amp; welcome<br>to class"}
        ]
        """#
}

private func build(_ fixture: DashboardFixture = .init()) async throws -> (DashboardData, FakeCanvas) {
    let canvas = FakeCanvas { fixture.reply($0) }
    let data = try await canvas.client().dashboard(options: .init(now: fixtureNow, calendar: chicago))
    return (data, canvas)
}

private func query(_ canvas: FakeCanvas, _ path: String) throws -> [URLQueryItem] {
    let request = try #require(canvas.requests.first { $0.url?.path() == path })
    return URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
}

private func values(_ items: [URLQueryItem], _ name: String) -> [String] {
    items.filter { $0.name == name }.compactMap(\.value)
}

@Suite("Dashboard builder")
struct DashboardBuilderTests {
    @Test("Lists every course you can open, sorted by name, with grades, weights and syllabus")
    func courses() async throws {
        let (data, canvas) = try await build()

        #expect(data.userName == "Sam")
        #expect(data.baseURL == canvas.baseURL)
        #expect(data.fetchedAt == fixtureNow)
        #expect(data.courses.map(\.id) == [201, 202, 203, 205, 206])

        let bio = try #require(data.courses.first)
        #expect(bio.name == "BIO 201: Cell Biology")
        #expect(bio.code == "BIO 201")
        #expect(bio.term == "Fall 2026")
        #expect(bio.score == 88.42)
        #expect(bio.grade == "B+")
        #expect(bio.weighted)
        #expect(bio.groups == [
            GradeGroup(name: "Exams", weight: 80, dropLowest: 0, dropHighest: 0),
            GradeGroup(name: "Quizzes", weight: 20, dropLowest: 1, dropHighest: 0)
        ])
        #expect(bio.syllabus == .text)
        #expect(bio.color == "#2E7D32")
        #expect(bio.url == canvas.baseURL.appending(path: "courses/201"))

        let byID = Dictionary(uniqueKeysWithValues: data.courses.map { ($0.id, $0) })
        #expect(byID[202]?.syllabus == .file)
        #expect(byID[202]?.color == nil)
        #expect(byID[203]?.syllabus == SyllabusKind.none)
        #expect(byID[203]?.gradesHidden == true)
        #expect(byID[203]?.score == nil)
        #expect(byID[203]?.weighted == false)

        // Every course is asked for its grade categories, including the one that fails.
        #expect(canvas.requests.filter { $0.url!.path().hasSuffix("/assignment_groups") }.count == 5)
        let courseQuery = try query(canvas, "/api/v1/courses")
        #expect(values(courseQuery, "include[]") == ["total_scores", "term", "syllabus_body", "favorites"])
        #expect(values(courseQuery, "enrollment_type") == ["student"])
        #expect(values(courseQuery, "enrollment_state") == ["active"])
    }

    @Test("Shows starred courses by default, and knows which have ended")
    func starredSelection() async throws {
        let (data, _) = try await build()
        #expect(data.courseSelection == .starred)
        #expect(data.courses.filter(\.shownByDefault).map(\.id) == [201, 202, 203])
        #expect(data.courses.filter(\.starred).map(\.id) == [201, 202, 203])
        #expect(data.courses.filter(\.ended).map(\.id) == [205])
    }

    @Test("With nothing (or everything) starred, shows courses that haven't ended", arguments: [
        Set<Int>(), [201, 202, 203, 205, 206]
    ])
    func currentSelection(starred: Set<Int>) async throws {
        let (data, _) = try await build(DashboardFixture(starred: starred))
        #expect(data.courseSelection == .current)
        #expect(data.courses.filter(\.shownByDefault).map(\.id) == [201, 202, 203, 206])
    }

    @Test("Coming up: skips announcements, unknown courses and undated items, sorted by time")
    func comingUp() async throws {
        let (data, canvas) = try await build()

        #expect(data.due.map(\.id) == [
            "assignment-9001", "assignment-9004", "assessment_request-9005", "discussion_topic-9010",
            "planner_note-9006", "calendar_event-9009", "something_new-9012", "quiz-q-7", "assignment-9003"
        ])
        #expect(data.due.map(\.kind) == [.assignment, .assignment, .peerReview, .discussion, .note, .event, .other, .quiz, .assignment])

        let byID = Dictionary(uniqueKeysWithValues: data.due.map { ($0.id, $0) })
        let lab = try #require(byID["assignment-9001"])
        #expect(lab.title == "Lab Report 8")
        #expect(lab.courseName == "BIO 201: Cell Biology")
        #expect(lab.points == 40)
        #expect(lab.dueAt == isoDate("2026-12-09T23:59:00Z"))
        #expect(lab.url == canvas.baseURL.appending(path: "courses/201/assignments/9001"))
        #expect(lab.isOpen)

        let problemSet = try #require(byID["assignment-9004"])
        #expect(problemSet.status.submitted && problemSet.status.late)
        #expect(problemSet.url?.host() == canvas.host)

        let note = try #require(byID["planner_note-9006"])
        #expect(note.courseID == nil)
        #expect(note.courseName == "Personal")
        #expect(note.url == nil)

        // Falls back to plannable_date; a javascript: link never becomes clickable.
        let discussion = try #require(byID["discussion_topic-9010"])
        #expect(discussion.dueAt == isoDate("2026-12-11T05:59:00Z"))
        #expect(discussion.status.markedDone)
        #expect(discussion.url == nil)

        #expect(byID["assessment_request-9005"]?.status == ItemStatus(
            submitted: false, graded: false, late: false, missing: false, excused: false, markedDone: false
        ))
        #expect(byID["something_new-9012"]?.title == "Named, not titled")
        #expect(byID["quiz-q-7"]?.points == 20)

        let plannerQuery = try query(canvas, "/api/v1/planner/items")
        #expect(values(plannerQuery, "start_date") == ["2026-12-09T06:00:00Z"])
        #expect(values(plannerQuery, "end_date") == ["2026-12-23T06:00:00Z"])
    }

    @Test("Due this week counts open graded work before the end of day 7, in your time zone")
    func dueThisWeek() async throws {
        let (data, _) = try await build()
        // BIO: Lab Report 8 today, and Quiz 9 at 11:59 pm on day 7 (already day 8 in UTC).
        // The final exam is on day 8. CHEM's work is submitted, and ENGL's peer review,
        // marked-done discussion and unknown item, and UNIV's event, aren't graded work to do.
        #expect(data.courses.map { [$0.id, $0.dueThisWeek] } == [[201, 2], [202, 0], [203, 0], [205, 0], [206, 0]])

        let filtered = data.filtered(by: DashboardFilter(showAllCourses: true), now: fixtureNow, calendar: chicago)
        #expect(filtered.dueThisWeek == data.courses.reduce(0) { $0 + $1.dueThisWeek })
    }

    @Test("Missing: skips work marked done and old courses; undated work goes last")
    func missing() async throws {
        let (data, canvas) = try await build()
        #expect(data.missing.map(\.title) == ["Lab 9 Pre-lab", "Quiz 7", "Reading journal"])
        #expect(data.missing.last?.dueAt == nil)
        #expect(data.missing.last?.points == 15)
        // No link from Canvas: falls back to the course.
        #expect(data.missing.first?.url == canvas.baseURL.appending(path: "courses/202"))
        #expect(data.courses.map(\.missingCount) == [1, 1, 1, 0, 0])

        let missingQuery = try query(canvas, "/api/v1/users/self/missing_submissions")
        #expect(values(missingQuery, "filter[]") == ["submittable"])
        #expect(values(missingQuery, "include[]") == ["planner_overrides"])
    }

    @Test("Announcements: newest first, undated last, HTML turned into text")
    func announcements() async throws {
        let (data, canvas) = try await build()
        #expect(data.announcements.map(\.title) == ["Welcome", "Final exam review", "Lab 10 is cancelled", "No date yet"])

        let welcome = data.announcements[0]
        #expect(welcome.courseID == 203)
        #expect(welcome.courseName == "ENGL 102: Writing & Argument")
        #expect(welcome.author == nil)
        #expect(welcome.snippet == "Hi there & welcome to class")

        #expect(data.announcements[1].snippet == "We’ll meet in Room 214 from 6–8pm. Bring questions on chapters 9–12; I'll go through last year's exam.")
        #expect(data.announcements[1].author == "Prof. Rivera")
        #expect(data.announcements[2].author == "Dr. Okafor")
        #expect(data.announcements[3].snippet == "")

        let announcementQuery = try query(canvas, "/api/v1/announcements")
        #expect(values(announcementQuery, "context_codes[]") == ["course_201", "course_202", "course_203", "course_205", "course_206"])
        #expect(values(announcementQuery, "start_date") == ["2026-11-25"])
        #expect(values(announcementQuery, "end_date") == ["2026-12-10"])
    }

    @Test("A section that fails shows a warning, and the rest still loads")
    func softFailures() async throws {
        let (data, _) = try await build()
        #expect(data.warnings == ["Grade categories for CHEM 110: General Chemistry: Canvas returned an error (500): Internal error."])
        #expect(data.courses.first { $0.id == 202 }?.groups == [])

        var broken = DashboardFixture()
        broken.failing = [
            "/api/v1/users/self/colors", "/api/v1/planner/items", "/api/v1/users/self/missing_submissions", "/api/v1/announcements"
        ]
        let (partial, _) = try await build(broken)
        #expect(partial.courses.count == 5)
        #expect(partial.due.isEmpty && partial.missing.isEmpty && partial.announcements.isEmpty)
        #expect(partial.warnings.map { $0.components(separatedBy: ":").first! } == [
            "Course colors", "Upcoming work", "Missing work", "Announcements"
        ])
    }

    @Test("A cancelled request stops the dashboard instead of leaving its section empty")
    func cancelledRequest() async throws {
        let canvas = FakeCanvas { request in
            request.url!.path() == "/api/v1/planner/items"
                ? .init(failure: URLError(.cancelled))
                : DashboardFixture().reply(request)
        }
        let error = await #expect(throws: CanvasError.self) {
            try await canvas.client().dashboard(options: .init(now: fixtureNow, calendar: chicago))
        }
        #expect(error?.isCancelled == true)
    }

    @Test("Cancelled after the courses load: stops, even when a section then fails for another reason")
    func cancelledPartway() async throws {
        let refresh = TaskHandle()
        let canvas = FakeCanvas { request in
            guard request.url!.path() == "/api/v1/planner/items" else { return DashboardFixture().reply(request) }
            // Like SwiftUI cancelling a pull to refresh: the courses are in, the other sections aren't.
            refresh.cancel()
            return .init(status: 500, body: #"{"errors":[{"message":"Internal error"}]}"#)
        }
        let client = try canvas.client()
        let (gate, open) = AsyncStream<Void>.makeStream()
        let task = Task {
            for await _ in gate {}
            return try await client.dashboard(options: .init(now: fixtureNow, calendar: chicago))
        }
        refresh.set(task)
        open.finish()
        let result = await task.result
        #expect(throws: CanvasError.cancelled) { try result.get() }
    }

    @Test("Your profile and course list must load", arguments: ["/api/v1/users/self", "/api/v1/courses"])
    func requiredSections(path: String) async throws {
        let canvas = FakeCanvas { request in
            request.url!.path() == path
                ? .init(status: 401, body: #"{"errors":[{"message":"Invalid access token."}]}"#)
                : DashboardFixture().reply(request)
        }
        let error = await #expect(throws: CanvasError.self) {
            try await canvas.client().dashboard(options: .init(now: fixtureNow, calendar: chicago))
        }
        #expect(error?.isUnauthorized == true)
    }

    @Test("With no courses, doesn't ask for announcements")
    func noCourses() async throws {
        let canvas = FakeCanvas { request in
            request.url!.path() == "/api/v1/courses" ? .init(body: "[]") : DashboardFixture().reply(request)
        }
        let data = try await canvas.client().dashboard(options: .init(now: fixtureNow, calendar: chicago))
        #expect(data.courses.isEmpty)
        #expect(data.announcements.isEmpty)
        // Course work is left out, but your own to-dos still show.
        #expect(data.due.map(\.id) == ["planner_note-9006"])
        #expect(!canvas.requests.contains { $0.url?.path() == "/api/v1/announcements" })
    }

    @Test("Syllabus: long text, a link to a file, or nothing", arguments: [
        (nil, SyllabusKind.none),
        ("", .none),
        ("<p> </p>", .none),
        ("<p>Office hours are on Tuesdays.</p>", .text),
        (#"<a href="/courses/1/files/42/download">Syllabus</a>"#, .file),
        (#"<a href="https://example.edu/syllabus.PDF">Syllabus</a>"#, .file),
        (#"<a href="https://example.edu/syllabus.docx">Syllabus</a>"#, .file),
        ("<p>\(String(repeating: "Long syllabus text. ", count: 20))<a href=\"/files/9\">PDF</a></p>", .text)
    ] as [(String?, SyllabusKind)])
    func syllabus(html: String?, expected: SyllabusKind) {
        #expect(classifySyllabus(html) == expected)
    }

    @Test("Runs at most `limit` at once and keeps the order")
    func limitedConcurrency() async throws {
        let running = RunningCount()
        let results = try await mapLimit(Array(1...10), limit: 3) { number in
            running.start()
            try? await Task.sleep(for: .milliseconds(5))
            running.finish()
            return number * 10
        }
        #expect(results == Array(stride(from: 10, through: 100, by: 10)))
        #expect(running.most <= 3)
    }
}

/// A task that a fake Canvas reply can cancel, set once the task exists.
final class TaskHandle: Sendable {
    private let task = Mutex<Task<DashboardData, any Error>?>(nil)
    func set(_ task: Task<DashboardData, any Error>) { self.task.withLock { $0 = task } }
    func cancel() { task.withLock { $0?.cancel() } }
}

/// How many tasks are running now, and the most there have been at once.
final class RunningCount: Sendable {
    private let state = Mutex((now: 0, most: 0))
    func start() { state.withLock { $0.now += 1; $0.most = max($0.most, $0.now) } }
    func finish() { state.withLock { $0.now -= 1 } }
    var most: Int { state.withLock { $0.most } }
}
