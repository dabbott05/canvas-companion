import Foundation
import Synchronization
import Testing
@testable import CanvasKit

/// One course's assignments and grades, as Canvas sends them.
private enum WorkFixture {
    static let course = "/api/v1/courses/301"
    static let groups = "/api/v1/courses/301/assignment_groups"
    static let assignment = "/api/v1/courses/301/assignments/41"
    static let submission = "/api/v1/courses/301/assignments/41/submissions/self"

    static func courseJSON(hidden: Bool = false) -> String {
        """
        {"id": 301, "name": "BIO 201", "apply_assignment_group_weights": true, "hide_final_grades": \(hidden),
         "grading_standard_id": 0, "grading_scheme": [["A", 0.9], ["B", 0.8], ["C", 0.7], ["F", 0]],
         "points_based_grading_scheme": false, "has_grading_periods": false,
         "enrollments": [{"type": "student", "computed_current_score": 85, "computed_current_grade": "B"}]}
        """
    }

    // Out of order: Labs is first in Canvas. Quizzes drops the lowest score.
    static let groupsJSON = """
        [{"id": 2, "name": "Quizzes", "position": 2, "group_weight": 40, "rules": {"drop_lowest": 1}, "assignments": [
           {"id": 22, "name": "Quiz 2", "position": 2, "points_possible": 10, "submission_types": ["online_quiz"],
            "due_at": "2026-12-10T23:59:00Z", "html_url": "/courses/301/assignments/22",
            "submission": {"score": 9, "grade": "9", "workflow_state": "graded", "posted_at": "2026-12-11T10:00:00Z"},
            "score_statistics": {"min": 4, "max": 10, "mean": 7.5}},
           {"id": 21, "name": "Quiz 1", "position": 1, "points_possible": 10, "submission_types": ["online_quiz"],
            "due_at": "2026-12-03T23:59:00Z",
            "submission": {"score": 5, "grade": "5", "workflow_state": "graded", "posted_at": "2026-12-04T10:00:00Z"}},
           {"id": 23, "name": "Quiz 3", "position": 3, "points_possible": 10, "submission_types": ["online_quiz"],
            "due_at": "2026-12-17T23:59:00Z",
            "submission": {"score": 8, "grade": "8", "workflow_state": "graded", "posted_at": "2026-12-18T10:00:00Z"}}]},
         {"id": 1, "name": "Labs", "position": 1, "group_weight": 60, "rules": {}, "assignments": [
           {"id": 11, "name": "Lab 1", "position": 1, "points_possible": 20, "submission_types": ["online_upload"],
            "due_at": "2026-12-01T23:59:00Z", "grading_type": "letter_grade",
            "submission": {"score": 16, "grade": "B", "workflow_state": "graded", "late": true, "points_deducted": 2,
                           "posted_at": "2026-12-02T10:00:00Z"}},
           {"id": 12, "name": "Lab 2", "position": 2, "points_possible": 20, "submission_types": ["online_upload"],
            "due_at": "2026-12-15T23:59:00Z", "submission": {"workflow_state": "graded", "posted_at": null}},
           {"id": 13, "name": "Lab 3", "position": 3, "points_possible": 20, "submission_types": ["online_upload"],
            "due_at": "2026-12-28T23:59:00Z", "submission": {"score": null, "workflow_state": "unsubmitted"}},
           {"id": 14, "name": "Lab safety", "position": 4, "points_possible": 0, "submission_types": ["not_graded"],
            "submission": {"score": null, "workflow_state": "unsubmitted"}}]}]
        """

    static let assignmentJSON = """
        {"id": 41, "name": "Essay 1", "assignment_group_id": 1, "points_possible": 30, "submission_types": ["online_upload"],
         "due_at": "2026-12-05T23:59:00Z", "html_url": "/courses/301/assignments/41",
         "description": "<h2>Prompt</h2><p>Write about <b>cells</b>.<br>Keep it short.</p><ul><li>One page</li><li>Cite &amp; quote</li></ul><script>alert(1)</script>",
         "rubric": [
           {"id": "8226_6432", "description": "Argument", "long_description": "Clear and supported", "points": 20,
            "ratings": [{"id": "r1", "description": "Strong", "points": 20}, {"id": "r2", "description": "Weak", "points": 10}]},
           {"id": "_77", "description": "Style", "points": 10, "ratings": [{"description": "Good", "points": 10}]},
           {"id": "_78", "description": "Practice row", "points": 5, "ignore_for_scoring": true, "ratings": []}],
         "rubric_settings": {"title": "Essay rubric", "points_possible": 30, "hide_score_total": false, "hide_points": false},
         "submission": {"score": 27, "grade": "27", "workflow_state": "graded", "posted_at": "2026-12-08T10:00:00Z"}}
        """

    static let submissionJSON = """
        {"id": 5, "score": 27, "workflow_state": "graded",
         "rubric_assessment": {"8226_6432": {"points": 20, "rating_id": "r1", "comments": "Well argued."},
                               "_77": {"points": 7, "rating_id": null, "comments": ""},
                               "_78": {"points": 5}},
         "submission_comments": [
           {"id": 1, "author_name": "Jo Adeyemi", "author": {"display_name": "Prof. Adeyemi"}, "comment": "Nice work.",
            "created_at": "2026-12-08T09:00:00Z"},
           {"id": 2, "author_name": "Jo Adeyemi", "comment": "   ", "created_at": "2026-12-08T09:05:00Z"}]}
        """

    static func canvas(_ replies: [String: FakeCanvas.Reply]) -> FakeCanvas {
        FakeCanvas { request in replies[request.url!.path()] ?? .init(status: 404, body: #"{"errors":[{"message":"not found"}]}"#) }
    }

    static let normal: [String: FakeCanvas.Reply] = [
        course: .init(body: courseJSON()),
        groups: .init(body: groupsJSON),
        assignment: .init(body: assignmentJSON),
        submission: .init(body: submissionJSON)
    ]
}

/// An assignment from Canvas's JSON, for checking how it reads.
private func assignment(_ json: String) throws -> CourseAssignment {
    let raw = try CanvasJSON.decoder().decode(RawAssignment.self, from: Data(json.utf8))
    return CourseAssignment(raw, groupID: 1, courseID: 301, baseURL: URL(string: "https://school.example.edu")!)
}

private let now = try! Date("2026-12-20T12:00:00Z", strategy: .iso8601)

@Suite("Course assignments and grades")
struct CourseWorkTests {
    @Test("Loads the groups and assignments in Canvas's order, with the total Canvas shows and each group's total")
    func loads() async throws {
        let canvas = WorkFixture.canvas(WorkFixture.normal)
        let work = try await canvas.client().courseWork(courseID: 301)

        #expect(work.groups.map(\.name) == ["Labs", "Quizzes"])
        #expect(work.groups.map { $0.assignments.map(\.id) } == [[11, 12, 13, 14], [21, 22, 23]])
        #expect(work.groups.map(\.weight) == [60, 40])
        #expect(work.groups[1].dropLowest == 1)
        #expect(work.weighted)
        #expect(work.canvasPercent == 85)
        #expect(work.canvasLetter == "B")
        #expect(work.scheme?.letter(for: 85) == "B")

        // Labs: 16/20 (Lab 2's grade isn't posted, so it doesn't count). Quizzes: drop the 5, 17/20.
        #expect(work.total(for: 1)?.percent == 80)
        #expect(work.total(for: 2)?.percent == 85)
        #expect(work.grade.dropped == [21])
        #expect(work.book.grade() == work.grade)
        // Lab 2 is graded with the grade hidden, and Lab safety isn't graded, so only Lab 3 is left.
        #expect(work.remaining.map(\.id) == [13])

        let quiz = try #require(work.assignments.first { $0.id == 22 })
        #expect(quiz.kind == .quiz)
        #expect(quiz.statistics == ScoreStatistics(low: 4, high: 10, mean: 7.5))
        #expect(quiz.url == canvas.baseURL.appending(path: "courses/301/assignments/22"))

        let requests = canvas.requests.compactMap(\.url)
        let courseQuery = try #require(requests.first { $0.path() == WorkFixture.course }.flatMap(queryItems))
        #expect(courseQuery.filter { $0.name == "include[]" }.map(\.value) == ["total_scores", "grading_scheme", "current_grading_period_scores"])
        let groupsQuery = try #require(requests.first { $0.path() == WorkFixture.groups }.flatMap(queryItems))
        #expect(groupsQuery.filter { $0.name == "include[]" }.map(\.value) == ["assignments", "submission", "score_statistics"])
        #expect(groupsQuery.filter { $0.name == "exclude_response_fields[]" }.map(\.value) == ["description", "rubric"])
    }

    @Test("When the instructor hides the total, it stays hidden, but each group's total still shows, as in Canvas")
    func hiddenTotal() async throws {
        var replies = WorkFixture.normal
        replies[WorkFixture.course] = .init(body: WorkFixture.courseJSON(hidden: true))
        let work = try await WorkFixture.canvas(replies).client().courseWork(courseID: 301)
        #expect(work.totalHidden)
        #expect(work.canvasPercent == nil)
        #expect(work.canvasLetter == nil)
        #expect(work.total(for: 1)?.percent == 80)
    }

    @Test("What happened to the work wins over timing, and a grade that isn't posted isn't no grade")
    func statuses() throws {
        func status(_ submission: String?, due: String = "2026-12-10T23:59:00Z", types: String = #"["online_upload"]"#) throws -> AssignmentStatus {
            let submissionField = submission.map { #", "submission": \#($0)"# } ?? ""
            return try assignment(#"{"id": 1, "points_possible": 10, "submission_types": \#(types), "due_at": "\#(due)"\#(submissionField)}"#)
                .status(now: now)
        }
        #expect(try status(#"{"score": 8, "workflow_state": "graded", "posted_at": "2026-12-11T00:00:00Z"}"#) == .graded)
        #expect(try status(#"{"score": 0, "workflow_state": "graded", "missing": true}"#) == .graded)
        #expect(try status(#"{"workflow_state": "graded", "posted_at": null}"#) == .gradeHidden)
        #expect(try status(#"{"excused": true, "workflow_state": "graded"}"#) == .excused)
        #expect(try status(#"{"score": 6, "workflow_state": "pending_review"}"#) == .pendingReview)
        #expect(try status(#"{"workflow_state": "submitted", "submitted_at": "2026-12-09T10:00:00Z"}"#) == .submitted)
        #expect(try status(#"{"workflow_state": "unsubmitted", "missing": true}"#) == .missing)
        #expect(try status(#"{"workflow_state": "unsubmitted"}"#) == .pastDue)
        #expect(try status(#"{"workflow_state": "unsubmitted"}"#, due: "2026-12-30T23:59:00Z") == .open)
        #expect(try status(nil, due: "2026-12-30T23:59:00Z") == .open)
        #expect(try status(#"{"workflow_state": "unsubmitted"}"#, types: #"["on_paper"]"#) == .nothingToSubmit)
        #expect(try status(#"{"workflow_state": "unsubmitted"}"#, types: #"["none"]"#) == .nothingToSubmit)
    }

    @Test("A shown-only field in an odd shape is left out, without losing the score the grade needs")
    func oddFields() throws {
        let odd = try assignment("""
            {"id": 1, "points_possible": 10, "submission_types": ["online_upload"], "due_at": 5, "grading_type": ["points"],
             "score_statistics": "hidden",
             "submission": {"score": 8, "workflow_state": "graded", "grade": 8, "late": "yes", "posted_at": false}}
            """)
        #expect(odd.submission?.score == 8)
        #expect(odd.submission?.grade == nil)
        #expect(odd.submission?.late == false)
        #expect(odd.dueAt == nil)
        #expect(odd.gradingType == .points)
        #expect(odd.statistics == nil)
        #expect(odd.status(now: now) == .graded)
    }

    @Test("By date: overdue, then upcoming soonest first, then undated, then past most recent first")
    func byDate() async throws {
        let work = try await WorkFixture.canvas(WorkFixture.normal).client().courseWork(courseID: 301)
        let sections = work.byDate(now: now)
        #expect(sections.map(\.section) == [.upcoming, .undated, .past])
        #expect(sections.map { $0.assignments.map(\.id) } == [[13], [14], [23, 12, 22, 21, 11]])

        // Lab 3 becomes overdue once it's past due.
        let later = try Date("2026-12-29T12:00:00Z", strategy: .iso8601)
        #expect(work.byDate(now: later).first?.section == .overdue)
        #expect(work.byDate(now: later).first?.assignments.map(\.id) == [13])
    }

    @Test("An assignment's page: instructions as paragraphs, the rubric with your marks, and comments")
    func details() async throws {
        let details = try await WorkFixture.canvas(WorkFixture.normal).client().assignmentDetails(courseID: 301, assignmentID: 41)

        #expect(details.assignment.name == "Essay 1")
        #expect(details.assignment.groupID == 1)
        #expect(details.description == ["Prompt", "Write about cells.\nKeep it short.", "• One page", "• Cite & quote"])

        let rubric = try #require(details.rubric)
        #expect(rubric.title == "Essay rubric")
        #expect(rubric.criteria.map(\.id) == ["8226_6432", "_77", "_78"])
        #expect(rubric.criteria[0].assessment == Rubric.Assessment(points: 20, ratingID: "r1", comments: "Well argued."))
        #expect(rubric.criteria[1].assessment == Rubric.Assessment(points: 7, ratingID: nil, comments: nil))
        #expect(rubric.criteria[1].ratings.map(\.id) == ["_77-0"])
        #expect(rubric.criteria[2].countsTowardScore == false)
        #expect(rubric.score == 27) // the practice row doesn't count

        #expect(details.comments.map(\.text) == ["Nice work."])
        #expect(details.comments.first?.author == "Prof. Adeyemi")
    }

    @Test("An assignment's page still shows when Canvas has no submission to show")
    func detailsWithoutSubmission() async throws {
        var replies = WorkFixture.normal
        replies[WorkFixture.submission] = nil
        let details = try await WorkFixture.canvas(replies).client().assignmentDetails(courseID: 301, assignmentID: 41)
        #expect(details.rubric?.criteria.count == 3)
        #expect(details.rubric?.criteria.allSatisfy { $0.assessment == nil } == true)
        #expect(details.rubric?.score == nil)
        #expect(details.comments.isEmpty)
    }

    @Test("Instructions become paragraphs: scripts dropped, lists bulleted, line breaks kept, tables by row")
    func paragraphs() {
        #expect(htmlParagraphs(nil) == [])
        #expect(htmlParagraphs("<p>One&nbsp;two</p>\n\n<p>  Three  </p>") == ["One two", "Three"])
        #expect(htmlParagraphs("<style>p{}</style><div>Line 1<br/>Line 2</div><script>x()</script>") == ["Line 1\nLine 2"])
        #expect(htmlParagraphs("<ol><li>First</li><li></li><li>Second &#x2019;s</li></ol>") == ["• First", "• Second \u{2019}s"])
        #expect(htmlParagraphs("<table><tr><td>A</td><td>B</td></tr><tr><td>C</td></tr></table>") == ["A B", "C"])
        #expect(htmlParagraphs("Plain text with <a href=\"x\">a link</a>") == ["Plain text with a link"])
    }
}

@Suite("Course page: assignments and grades")
@MainActor
struct CoursePageWorkTests {
    @Test("Loads assignments and grades when first opened, keeps them, and keeps each assignment's page")
    func keepsForTheSession() async throws {
        let canvas = WorkFixture.canvas(WorkFixture.normal)
        let page = CoursePage(courseID: 301, courseName: "BIO 201", client: try canvas.client())

        #expect(page.work.value == nil)
        await page.openWork()
        await page.openWork()
        #expect(page.work.value?.groups.count == 2)
        #expect(canvas.requests.count { $0.url?.path() == WorkFixture.groups } == 1)

        await page.openDetails(for: 41)
        await page.openDetails(for: 41)
        #expect(page.details(for: 41).value?.assignment.name == "Essay 1")
        #expect(page.details(for: 99).value == nil)
        #expect(canvas.requests.count { $0.url?.path() == WorkFixture.assignment } == 1)

        await page.loadWork()
        #expect(canvas.requests.count { $0.url?.path() == WorkFixture.groups } == 2)
        // The overview hasn't loaded, and didn't need to.
        #expect(canvas.requests.allSatisfy { $0.url?.path().hasSuffix("/tabs") == false })
    }

    @Test("A rejected token on the Assignments page counts as a rejected token")
    func rejectedToken() async throws {
        var replies = WorkFixture.normal
        replies[WorkFixture.groups] = .init(
            status: 401,
            headers: ["Content-Type": "application/json", "WWW-Authenticate": #"Bearer realm="canvas-lms""#],
            body: #"{"errors":[{"message":"Invalid access token."}]}"#
        )
        let page = CoursePage(courseID: 301, courseName: "BIO 201", client: try WorkFixture.canvas(replies).client())
        await page.openWork()
        #expect(page.work.error?.isUnauthorized == true)
        #expect(page.isUnauthorized)
        #expect(page.error == nil) // the overview itself is fine
    }

    @Test("An assignment Canvas won't show is unavailable, not an error")
    func refusedAssignment() async throws {
        var replies = WorkFixture.normal
        replies[WorkFixture.assignment] = .init(status: 403, body: #"{"status":"unauthorized","errors":[{"message":"user not authorized to perform that action"}]}"#)
        let page = CoursePage(courseID: 301, courseName: "BIO 201", client: try WorkFixture.canvas(replies).client())
        await page.openDetails(for: 41)
        #expect(page.details(for: 41).isUnavailable)
        #expect(page.details(for: 41).error == nil)
    }
}

private func queryItems(_ url: URL) -> [URLQueryItem]? {
    URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
}
