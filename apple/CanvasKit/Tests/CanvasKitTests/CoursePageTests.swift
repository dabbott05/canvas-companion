import Foundation
import Synchronization
import Testing
@testable import CanvasKit

/// Canvas's answers for one course's page. Tests change them to see how the page copes.
private final class FakeCourse: Sendable {
    typealias Replies = [String: FakeCanvas.Reply]

    static let tabs = "/api/v1/courses/201/tabs"
    static let users = "/api/v1/courses/201/users"
    static let announcements = "/api/v1/announcements"

    private let box: Box
    let canvas: FakeCanvas

    private final class Box: Sendable {
        let replies = Mutex<Replies>(FakeCourse.normal)
    }

    init() {
        let box = Box()
        self.box = box
        canvas = FakeCanvas { request in
            box.replies.withLock { $0[request.url!.path()] } ?? .init(status: 500)
        }
    }

    subscript(path: String) -> FakeCanvas.Reply? {
        get { box.replies.withLock { $0[path] } }
        set { box.replies.withLock { $0[path] = newValue } }
    }

    @MainActor
    func page() throws -> CoursePage {
        CoursePage(courseID: 201, courseName: "BIO 201: Cell Biology", client: try canvas.client())
    }

    static let normal: Replies = [
        // Out of order, with a renamed tab, a hidden one, a staff-only one and links the instructor added.
        tabs: .init(body: """
            [{"id": "home", "label": "Home", "html_url": "/courses/201", "position": 1, "visibility": "public", "type": "internal"},
             {"id": "modules", "label": "Weekly Plan", "html_url": "/courses/201/modules", "position": 3, "visibility": "public", "type": "internal"},
             {"id": "assignments", "label": "Assignments", "html_url": "/courses/201/assignments", "position": 2, "visibility": "public", "type": "internal"},
             {"id": "files", "label": "Files", "html_url": "/courses/201/files", "position": 4, "hidden": true, "visibility": "public", "type": "internal"},
             {"id": "settings", "label": "Settings", "html_url": "/courses/201/settings", "position": 5, "visibility": "admins", "type": "internal"},
             {"id": "nav_menu_link_5", "label": "Textbook", "html_url": "https://books.example.com/bio", "position": 6, "visibility": "public", "type": "external"},
             {"id": "nav_menu_link_6", "label": "Odd link", "html_url": "javascript:alert(1)", "position": 7, "visibility": "public", "type": "external"}]
            """),
        users: .init(body: """
            [{"id": 3, "name": "Avery Shaw", "enrollments": [{"type": "TaEnrollment"}]},
             {"id": 2, "name": "Sam Rivera", "enrollments": [{"type": "TaEnrollment"}, {"type": "TeacherEnrollment"}]},
             {"id": 1, "name": "Jo Adeyemi", "enrollments": [{"type": "TeacherEnrollment"}]}]
            """),
        announcements: .init(body: """
            [{"id": 9, "title": "Welcome", "context_code": "course_201", "posted_at": "2026-08-24T15:00:00Z",
              "html_url": "/courses/201/discussion_topics/9", "message": "<p>Read the <b>syllabus</b> first.</p>", "user_name": "Jo Adeyemi"}]
            """)
    ]
}

private let notAuthorized = #"{"status":"unauthorized","errors":[{"message":"user not authorized to perform that action"}]}"#

@Suite("Course page")
@MainActor
struct CoursePageTests {
    @Test("Sections follow the course's own tabs: in order, renamed ones kept, hidden and staff-only ones left out")
    func tabs() async throws {
        let course = FakeCourse()
        let tabs = try await course.canvas.client().courseTabs(courseID: 201)
        #expect(tabs.map(\.id) == ["assignments", "modules", "nav_menu_link_5"])
        #expect(tabs.map(\.label) == ["Assignments", "Weekly Plan", "Textbook"])
        #expect(tabs[0].url.absoluteString == "\(course.canvas.baseURL)/courses/201/assignments")
        #expect(tabs[2].url.absoluteString == "https://books.example.com/bio")
    }

    @Test("Instructors come before TAs, and someone who is both is an instructor")
    func teachers() async throws {
        let course = FakeCourse()
        let teachers = try await course.canvas.client().courseTeachers(courseID: 201)
        #expect(teachers.map(\.name) == ["Jo Adeyemi", "Sam Rivera", "Avery Shaw"])
        #expect(teachers.map(\.role) == [.instructor, .instructor, .assistant])
        let request = try #require(course.canvas.requestLines.first)
        #expect(request.contains("enrollment_type%5B%5D=teacher&enrollment_type%5B%5D=ta")) // never classmates
    }

    @Test("Finds the latest announcement even when it's older than Canvas's usual 14 days")
    func latestAnnouncement() async throws {
        let course = FakeCourse()
        let latest = try await course.canvas.client().latestAnnouncement(courseID: 201, courseName: "BIO 201", now: fixtureNow)
        #expect(latest?.title == "Welcome")
        #expect(latest?.snippet == "Read the syllabus first.")
        #expect(latest?.courseID == 201)
        let request = try #require(course.canvas.requestLines.first)
        #expect(request.contains("context_codes%5B%5D=course_201&latest_only=true&start_date=2021-12-10&end_date=2026-12-10"))
    }

    @Test("Loads when first opened, then keeps it for the session")
    func loadsOnce() async throws {
        let course = FakeCourse()
        let page = try course.page()
        await page.open()
        #expect(page.tabs.value?.count == 3)
        #expect(page.teachers.value?.count == 3)
        #expect(page.latestAnnouncement.value??.title == "Welcome")
        #expect(page.error == nil)
        #expect(course.canvas.requests.count == 3)

        await page.open()
        #expect(course.canvas.requests.count == 3)
        await page.load()
        #expect(course.canvas.requests.count == 6)
    }

    @Test("No announcements is an answer, not a failure")
    func noAnnouncements() async throws {
        let course = FakeCourse()
        course[FakeCourse.announcements] = .init(body: "[]")
        let page = try course.page()
        await page.open()
        #expect(page.latestAnnouncement.value == .some(.none))
        #expect(page.error == nil)
    }

    @Test("A part Canvas refuses is unavailable, and the rest still loads", arguments: [
        FakeCanvas.Reply(status: 403, body: notAuthorized),
        FakeCanvas.Reply(status: 404, body: #"{"errors":[{"message":"The specified resource does not exist."}]}"#),
        FakeCanvas.Reply(status: 401, body: notAuthorized) // what Canvas can send instead of 403
    ])
    func refused(reply: FakeCanvas.Reply) async throws {
        let course = FakeCourse()
        course[FakeCourse.users] = reply
        let page = try course.page()
        await page.open()
        #expect(page.teachers.isUnavailable)
        #expect(page.teachers.value == nil)
        #expect(page.error == nil)
        #expect(page.tabs.value?.count == 3)

        // It's an answer, so opening the course again doesn't ask again.
        await page.open()
        #expect(course.canvas.requests.count == 3)
    }

    @Test("A rejected token is still a rejected token", arguments: [
        FakeCanvas.Reply(status: 401, body: #"{"errors":[{"message":"Invalid access token."}]}"#),
        FakeCanvas.Reply(status: 401, headers: ["WWW-Authenticate": #"Bearer realm="canvas-lms""#], body: notAuthorized)
    ])
    func rejectedToken(reply: FakeCanvas.Reply) async throws {
        let course = FakeCourse()
        course[FakeCourse.announcements] = reply
        course[FakeCourse.tabs] = .init(status: 500)
        let page = try course.page()
        await page.open()
        #expect(page.error?.isUnauthorized == true) // ahead of the tabs' own error
        #expect(!page.latestAnnouncement.isUnavailable)
    }

    @Test("Too many requests is an error to retry, not a refusal")
    func rateLimited() async throws {
        let course = FakeCourse()
        course[FakeCourse.tabs] = .init(status: 403, body: "403 Forbidden (Rate Limit Exceeded)")
        let page = try course.page()
        await page.open()
        #expect(!page.tabs.isUnavailable)
        #expect(page.error?.message.contains("too many requests") == true)
    }

    @Test("A failed refresh keeps what was there, and opening again retries")
    func failedRefresh() async throws {
        let course = FakeCourse()
        let page = try course.page()
        await page.open()
        course[FakeCourse.tabs] = .init(failure: URLError(.notConnectedToInternet))
        await page.load()
        #expect(page.tabs.value?.count == 3)
        #expect(page.error?.isUnreachable == true)

        course[FakeCourse.tabs] = FakeCourse.normal[FakeCourse.tabs]
        await page.open()
        #expect(page.error == nil)
    }

    @Test("A cancelled load changes nothing, and opening again loads what's missing")
    func cancelled() async throws {
        let course = FakeCourse()
        for path in FakeCourse.normal.keys { course[path] = .init(failure: URLError(.cancelled)) }
        let page = try course.page()
        await page.open()
        #expect(page.tabs.value == nil)
        #expect(page.error == nil)

        for (path, reply) in FakeCourse.normal { course[path] = reply }
        await page.open()
        #expect(page.tabs.value?.count == 3)

        for path in FakeCourse.normal.keys { course[path] = .init(failure: URLError(.cancelled)) }
        await page.load()
        #expect(page.tabs.value?.count == 3)
        #expect(page.error == nil)
    }

    @Test("Up next is this course's open work that isn't past due, and only a few")
    func upNext() {
        func hours(_ count: Double) -> Date { fixtureNow.addingTimeInterval(count * 3600) }
        let data = DashboardData(
            userName: "Sam", baseURL: URL(string: "https://school.example.edu")!, fetchedAt: fixtureNow,
            courses: [], courseSelection: .current,
            due: [
                dueItem("past due", due: hours(-1)),
                dueItem("first", due: hours(1)),
                dueItem("another course", course: 2, due: hours(2)),
                dueItem("no course", course: nil, due: hours(2)),
                dueItem("submitted", due: hours(3), submitted: true),
                dueItem("second", kind: .event, due: hours(4)),
                dueItem("third", due: hours(5)),
                dueItem("fourth", due: hours(6))
            ],
            missing: [], announcements: [], warnings: []
        )
        #expect(data.upNext(courseID: 1, now: fixtureNow).map(\.id) == ["first", "second", "third"])
        #expect(data.upNext(courseID: 2, now: fixtureNow).map(\.id) == ["another course"])
        #expect(data.upNext(courseID: 1, now: hours(7)).isEmpty)
    }
}
