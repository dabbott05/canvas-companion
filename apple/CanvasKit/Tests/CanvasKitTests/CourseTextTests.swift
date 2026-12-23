import Foundation
import Testing
@testable import CanvasKit

/// One course's announcements and syllabus, as Canvas sends them.
private enum TextFixture {
    static let announcements = "/api/v1/announcements"
    static let course = "/api/v1/courses/401"

    // Out of order, as Canvas can send them across pages.
    static let announcementsJSON = """
        [{"id": 7, "title": "Lab moved", "posted_at": "2026-12-01T15:00:00Z", "html_url": "/courses/401/discussion_topics/7",
          "message": "<p>Lab is in <b>room 214</b> this week.</p>", "author": {"display_name": "Prof. Rivera"},
          "read_state": "read", "context_code": "course_401"},
         {"id": 9, "title": "Final review", "posted_at": "2026-12-18T09:30:00Z", "html_url": "/courses/401/discussion_topics/9",
          "message": "<h3>Review</h3><p>Bring questions.</p><img src='/files/4/preview' alt='Map'><script>track()</script>", "user_name": "Marcus Bell",
          "read_state": "unread",
          "attachments": [{"id": 31, "display_name": "Review sheet.pdf", "url": "/files/31/download?verifier=x", "size": 20480},
                          {"id": 32, "filename": "notes.txt", "url": "javascript:alert(1)"},
                          {"id": "not a number"}]},
         {"id": 8, "title": "Odd fields", "posted_at": null, "html_url": "/courses/401/discussion_topics/8",
          "message": null, "read_state": 5, "attachments": "none"}]
        """

    static func courseJSON(syllabus: String?) -> String {
        let body = syllabus.map { "\"\($0)\"" } ?? "null"
        return #"{"id": 401, "name": "BIO 201", "syllabus_body": \#(body)}"#
    }

    static func canvas(_ replies: [String: FakeCanvas.Reply]) -> FakeCanvas {
        FakeCanvas { request in replies[request.url!.path()] ?? .init(status: 404, body: #"{"errors":[{"message":"not found"}]}"#) }
    }

    static let normal: [String: FakeCanvas.Reply] = [
        announcements: .init(body: announcementsJSON),
        course: .init(body: courseJSON(syllabus: #"<h2>Grading</h2><p>See the <a href='/courses/401/files/3/download'>syllabus PDF</a>.</p>"#))
    ]
}

private let now = try! Date("2026-12-20T12:00:00Z", strategy: .iso8601)

@Suite("Announcements and syllabus")
struct CourseTextTests {
    @Test("Loads every announcement from the last 5 years, newest first, with whole messages")
    func announcements() async throws {
        let canvas = TextFixture.canvas(TextFixture.normal)
        let found = try await canvas.client().announcements(courseID: 401, now: now)

        let request = try #require(canvas.requests.first?.url)
        let query = URLComponents(url: request, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(URLQueryItem(name: "context_codes[]", value: "course_401")))
        #expect(query.contains(URLQueryItem(name: "start_date", value: "2021-12-21")))
        #expect(query.contains(URLQueryItem(name: "end_date", value: "2026-12-21")))
        #expect(!query.contains { $0.name == "latest_only" })

        #expect(found.map(\.id) == [9, 7, 8]) // undated last
        let review = found[0]
        #expect(review.author == "Marcus Bell")
        #expect(review.isUnread)
        #expect(outline(review.message) == ["### Review", "Bring questions.", "image: Map <\(canvas.baseURL.absoluteString)/files/4/preview>"])
        #expect(review.preview == "Review Bring questions.")
        #expect(review.url == canvas.baseURL.appending(path: "courses/401/discussion_topics/9"))
        // The download link stays on Canvas; one that runs code and one that can't be read are left out.
        #expect(review.attachments == [
            FileLink(id: 31, name: "Review sheet.pdf", url: URL(string: "/files/31/download?verifier=x", relativeTo: canvas.baseURL)!.absoluteURL, size: 20480)
        ])

        #expect(found[1].author == "Prof. Rivera")
        #expect(!found[1].isUnread)
        #expect(outline(found[1].message) == ["Lab is in **room 214** this week."])

        // Fields that are only shown can't lose the announcement.
        #expect(found[2].title == "Odd fields")
        #expect(found[2].message.isEmpty)
        #expect(found[2].attachments.isEmpty)
        #expect(!found[2].isUnread)
    }

    @Test("The syllabus is the page the instructor wrote, and its links to files stay links")
    func syllabus() async throws {
        let canvas = TextFixture.canvas(TextFixture.normal)
        let syllabus = try await canvas.client().syllabus(courseID: 401)
        #expect(canvas.requests.first?.url?.query()?.contains("include%5B%5D=syllabus_body") == true)
        #expect(outline(syllabus.body) == [
            "## Grading",
            "See the [syllabus PDF](\(canvas.baseURL.absoluteString)/courses/401/files/3/download)."
        ])
        #expect(syllabus.url == canvas.baseURL.appending(path: "courses/401/assignments/syllabus"))
        // Little text and a link to a file: the syllabus is that file.
        #expect(syllabus.files.map(\.text) == ["syllabus PDF"])
        #expect(syllabus.files.first?.url.path() == "/courses/401/files/3/download")
    }

    @Test("A syllabus written out on the page isn't treated as a file, even when it links to one")
    func writtenSyllabus() async throws {
        var replies = TextFixture.normal
        let long = String(repeating: "Grading is based on exams, quizzes and labs. ", count: 8)
        replies[TextFixture.course] = .init(body: TextFixture.courseJSON(syllabus: "<p>\(long)</p><p><a href='/courses/401/files/3/download'>Printable copy</a></p>"))
        let syllabus = try await TextFixture.canvas(replies).client().syllabus(courseID: 401)
        #expect(syllabus.files.isEmpty)
        #expect(syllabus.body.links.map(\.text) == ["Printable copy"])
    }

    @Test("A course without a syllabus has an empty one, not an error")
    func noSyllabus() async throws {
        for body: String? in [nil, "", "<p>&nbsp;</p>"] {
            var replies = TextFixture.normal
            replies[TextFixture.course] = .init(body: TextFixture.courseJSON(syllabus: body))
            let syllabus = try await TextFixture.canvas(replies).client().syllabus(courseID: 401)
            #expect(syllabus.body.isEmpty)
        }
    }
}

@Suite("Course page: announcements and syllabus")
@MainActor
struct CoursePageTextTests {
    @Test("Loads announcements and the syllabus when first opened, and keeps them")
    func keepsForTheSession() async throws {
        let canvas = TextFixture.canvas(TextFixture.normal)
        let page = CoursePage(courseID: 401, courseName: "BIO 201", client: try canvas.client())

        await page.openAnnouncements()
        await page.openAnnouncements()
        #expect(page.announcements.value?.count == 3)
        #expect(canvas.requests.count { $0.url?.path() == TextFixture.announcements } == 1)

        await page.openSyllabus()
        await page.openSyllabus()
        #expect(page.syllabus.value?.body.isEmpty == false)
        #expect(canvas.requests.count { $0.url?.path() == TextFixture.course } == 1)

        await page.loadAnnouncements()
        #expect(canvas.requests.count { $0.url?.path() == TextFixture.announcements } == 2)
    }

    @Test("An announcement's page loads the list again when the announcement isn't in it yet")
    func newAnnouncement() async throws {
        let canvas = TextFixture.canvas(TextFixture.normal)
        let page = CoursePage(courseID: 401, courseName: "BIO 201", client: try canvas.client())
        func loads() -> Int { canvas.requests.count { $0.url?.path() == TextFixture.announcements } }

        await page.openAnnouncement(9)
        #expect(loads() == 1)
        await page.openAnnouncement(9)
        await page.openAnnouncement(7)
        #expect(loads() == 1)

        // Posted after the list loaded.
        await page.openAnnouncement(10)
        #expect(loads() == 2)
        #expect(page.announcements.value?.count == 3)
    }

    @Test("A syllabus Canvas won't show is unavailable, and a rejected token counts as one")
    func refusedAndRejected() async throws {
        var replies = TextFixture.normal
        replies[TextFixture.course] = .init(status: 403, body: #"{"status":"unauthorized","errors":[{"message":"user not authorized to perform that action"}]}"#)
        replies[TextFixture.announcements] = .init(
            status: 401,
            headers: ["Content-Type": "application/json", "WWW-Authenticate": #"Bearer realm="canvas-lms""#],
            body: #"{"errors":[{"message":"Invalid access token."}]}"#
        )
        let page = CoursePage(courseID: 401, courseName: "BIO 201", client: try TextFixture.canvas(replies).client())

        await page.openSyllabus()
        #expect(page.syllabus.isUnavailable)
        #expect(page.syllabus.error == nil)
        #expect(!page.isUnauthorized)

        await page.openAnnouncements()
        #expect(page.announcements.error?.isUnauthorized == true)
        #expect(page.isUnauthorized)
    }
}
