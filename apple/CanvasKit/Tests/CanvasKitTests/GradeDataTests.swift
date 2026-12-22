import Foundation
import Testing
@testable import CanvasKit

/// An assignment as Canvas sends it in an assignment group, with the student's submission.
private func assignmentJSON(
    _ id: Int,
    points: Double? = 10,
    score: Double? = nil,
    state: String = "graded",
    excused: Bool = false,
    types: [String] = ["online_upload"],
    omit: Bool = false,
    published: Bool = true
) -> String {
    let typeList = types.map { "\"\($0)\"" }.joined(separator: ",")
    let pointsText = points.map { "\($0)" } ?? "null"
    let scoreText = score.map { "\($0)" } ?? "null"
    return """
        {"id": \(id), "name": "Work \(id)", "points_possible": \(pointsText), "submission_types": [\(typeList)],
         "omit_from_final_grade": \(omit), "published": \(published),
         "submission": {"score": \(scoreText), "excused": \(excused), "workflow_state": "\(state)"}}
        """
}

private func groupJSON(_ id: Int, position: Int, weight: Double, rules: String = "{}", _ assignments: String...) -> String {
    """
    {"id": \(id), "name": "Group \(id)", "position": \(position), "group_weight": \(weight), "rules": \(rules),
     "assignments": [\(assignments.joined(separator: ","))]}
    """
}

@Suite("Grade data from Canvas")
struct GradeDataTests {
    @Test("Reads assignment groups into the engine's grade book")
    func readsGroups() throws {
        let json = "[" + [
            groupJSON(2, position: 2, weight: 40, rules: #"{"drop_lowest": 1, "drop_highest": 0, "never_drop": [21, "22"]}"#,
                      assignmentJSON(21, score: 8), assignmentJSON(22, score: 9)),
            groupJSON(1, position: 1, weight: 60,
                      assignmentJSON(11, score: 9.5),
                      assignmentJSON(12, score: nil, state: "unsubmitted"),
                      assignmentJSON(13, score: 7, state: "pending_review"),
                      assignmentJSON(14, score: nil, excused: true),
                      assignmentJSON(15, points: nil, score: 2),
                      #"{"id": 16, "name": "No submission yet", "points_possible": 5}"#,
                      #"{"id": 17, "points_possible": 5, "submission": false}"#)
        ].joined(separator: ",") + "]"
        let groups = try CanvasJSON.decoder().decode([RawGroup].self, from: Data(json.utf8))
        let book = GradeBook(weightedGroups: true, groups: groups)

        #expect(book.weightedGroups)
        #expect(book.groups.map(\.id) == [1, 2]) // in Canvas's order
        #expect(book.groups[1].weight == 40)
        #expect(book.groups[1].dropLowest == 1)
        #expect(book.groups[1].neverDrop == [21, 22])

        let work = Dictionary(uniqueKeysWithValues: book.groups[0].assignments.map { ($0.id, $0) })
        #expect(work[11]?.score == 9.5 && work[11]?.name == "Work 11")
        #expect(work[12]?.score == nil)
        #expect(work[13]?.pendingReview == true)
        #expect(work[14]?.excused == true)
        #expect(work[15]?.pointsPossible == 0)
        #expect(work[16]?.score == nil && work[16]?.counts == true)
        #expect(work[17]?.score == nil && work[17]?.name == "")
    }

    @Test("Work Canvas never counts: not graded, pages, unpublished, or left out of the final grade")
    func notCounted() throws {
        let json = "[" + groupJSON(1, position: 1, weight: 0,
            assignmentJSON(1, score: 10),
            assignmentJSON(2, score: 0, types: ["not_graded"]),
            assignmentJSON(3, score: 0, types: ["wiki_page"]),
            assignmentJSON(4, score: 0, published: false),
            assignmentJSON(5, score: 0, omit: true),
            assignmentJSON(6, score: 10, types: ["online_upload", "not_graded"])
        ) + "]"
        let book = GradeBook(weightedGroups: false, groups: try CanvasJSON.decoder().decode([RawGroup].self, from: Data(json.utf8)))
        #expect(book.groups[0].assignments.filter(\.counts).map(\.id) == [1, 6])
        #expect(book.grade().percent == 100)
    }

    @Test("Asks Canvas for assignments and submissions, without descriptions, across every page")
    func request() async throws {
        let canvas = FakeCanvas { request in
            let url = request.url!
            let page = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value
            if page == "2" {
                return .init(body: "[" + groupJSON(2, position: 2, weight: 0, assignmentJSON(21, score: 5)) + "]")
            }
            let next = "<https://\(url.host()!)/api/v1/courses/7/assignment_groups?page=2>; rel=\"next\""
            return .init(headers: ["Link": next], body: "[" + groupJSON(1, position: 1, weight: 0, assignmentJSON(11, score: 10)) + "]")
        }
        let book = try await canvas.client().gradeBook(courseID: 7, weightedGroups: false)
        #expect(book.groups.map(\.id) == [1, 2])
        #expect(book.grade().percent == 75)

        let first = try #require(canvas.requests.first?.url)
        #expect(first.path() == "/api/v1/courses/7/assignment_groups")
        let query = URLComponents(url: first, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.filter { $0.name == "include[]" }.map(\.value) == ["assignments", "submission"])
        #expect(query.filter { $0.name == "exclude_response_fields[]" }.map(\.value) == ["description", "rubric"])
    }

    @Test("Grading scheme rows come as pairs or as objects")
    func schemeRows() throws {
        let rows = try CanvasJSON.decoder().decode([RawSchemeRow].self, from: Data(#"[["A", 0.9], {"name": "B", "value": 0.8}, ["F", 0]]"#.utf8))
        let scheme = GradingScheme(canvas: rows)
        #expect(scheme.rows.map(\.name) == ["A", "B", "F"])
        #expect(scheme.letter(for: 85) == "B")
    }
}

// MARK: - The check

/// A small Canvas with one course for each thing the check reports.
private struct CheckFixture {
    static let defaultScheme = #"[["A", 0.94], ["A-", 0.9], ["B+", 0.87], ["B", 0.84], ["B-", 0.8], ["F", 0]]"#

    static func course(
        _ id: Int,
        _ name: String,
        weighted: Bool = false,
        score: Double?,
        grade: String?,
        hidden: Bool = false,
        weightedPeriods: Bool = false,
        pointsScheme: Bool = false,
        usesScheme: Bool = true,
        scheme: String = defaultScheme
    ) -> String {
        let scoreText = score.map { "\($0)" } ?? "null"
        let gradeText = grade.map { "\"\($0)\"" } ?? "null"
        return """
            {"id": \(id), "name": "\(name)", "apply_assignment_group_weights": \(weighted), "hide_final_grades": \(hidden),
             "grading_standard_id": \(usesScheme ? "0" : "null"),
             "grading_scheme": \(scheme), "points_based_grading_scheme": \(pointsScheme),
             "has_grading_periods": \(weightedPeriods), "has_weighted_grading_periods": \(weightedPeriods),
             "enrollments": [{"type": "student", "computed_current_score": \(scoreText), "computed_current_grade": \(gradeText)}]}
            """
    }

    static let courses = "[" + [
        course(1, "Matches", weighted: true, score: 85, grade: "B"),
        course(2, "Off by a point", score: 86, grade: "B"),
        course(3, "Wrong letter", score: 90, grade: "A"),
        course(4, "Hidden", score: 90, grade: "A-", hidden: true),
        course(5, "Broken", score: 90, grade: "A-"),
        course(6, "Weighted periods", score: 80, grade: "B-", weightedPeriods: true),
        course(7, "Points scheme", score: 90, grade: "4.5 pts", pointsScheme: true),
        course(8, "Nothing graded", score: nil, grade: nil),
        // Canvas sends its default scheme with this one too, but shows no letter.
        course(9, "No scheme", score: 90, grade: nil, usesScheme: false),
        #"{"id": 10, "access_restricted_by_date": true}"#
    ].joined(separator: ",") + "]"

    static func reply(_ request: URLRequest) -> FakeCanvas.Reply {
        switch request.url!.path() {
        case "/api/v1/courses":
            return .init(body: courses)
        case "/api/v1/courses/1/assignment_groups":
            // 90% at 50, 80% at 50.
            return .init(body: "[" + groupJSON(1, position: 1, weight: 50, assignmentJSON(1, score: 9)) + ","
                + groupJSON(2, position: 2, weight: 50, assignmentJSON(2, score: 8)) + "]")
        case "/api/v1/courses/5/assignment_groups":
            return .init(status: 500, body: #"{"errors":[{"message":"Internal error"}]}"#)
        case "/api/v1/courses/8/assignment_groups":
            return .init(body: "[" + groupJSON(1, position: 1, weight: 0, assignmentJSON(1, score: nil, state: "unsubmitted")) + "]")
        default:
            // 9/10 and a dropped 1/10: 90%.
            return .init(body: "[" + groupJSON(1, position: 1, weight: 0, rules: #"{"drop_lowest": 1}"#,
                                                 assignmentJSON(1, score: 9), assignmentJSON(2, score: 1)) + "]")
        }
    }
}

@Suite("Grade check")
struct GradeCheckTests {
    @Test("Compares each course with Canvas's total and letter")
    func results() async throws {
        let canvas = FakeCanvas(CheckFixture.reply)
        let checks = try await canvas.client().checkGrades()
        let byName = Dictionary(uniqueKeysWithValues: checks.map { ($0.courseName, $0) })

        #expect(checks.map(\.courseID) == [1, 2, 3, 4, 5, 6, 7, 8, 9]) // not the one you can't open yet
        #expect(byName["Matches"]?.result == .matches)
        #expect(byName["Matches"]?.percent == 85)
        #expect(byName["Matches"]?.letter == "B")

        #expect(byName["Off by a point"]?.result == .differs)
        #expect(byName["Off by a point"]?.percent == 90)
        #expect(byName["Wrong letter"]?.result == .differs) // 90 is an A- in this scheme
        #expect(byName["Wrong letter"]?.letter == "A-")
        #expect(byName["Hidden"]?.result == .noCanvasTotal)
        #expect(byName["Hidden"]?.percent == 90) // the engine still works it out
        #expect(byName["Broken"]?.result == .failed("Canvas returned an error (500): Internal error."))
        #expect(byName["Weighted periods"]?.result == .differs)
        #expect(byName["Weighted periods"]?.notes.first?.contains("#8") == true)
        #expect(byName["Points scheme"]?.result == .matches) // the percent matches; letters aren't compared
        #expect(byName["Points scheme"]?.letter == nil)
        #expect(byName["Points scheme"]?.notes.first?.contains("points-based") == true)
        #expect(byName["Nothing graded"]?.result == .noCanvasTotal)
        #expect(byName["Nothing graded"]?.percent == nil)
        #expect(byName["No scheme"]?.result == .matches)
        #expect(byName["No scheme"]?.letter == nil)
    }

    @Test("A grading scheme it can't read leaves out the letter, not the course list")
    func unreadableScheme() async throws {
        let courses = "[" + [
            CheckFixture.course(20, "Odd scheme", score: 90, grade: "A-", scheme: #"[["A", "0.9"], ["F", null]]"#),
            CheckFixture.course(21, "Usual scheme", score: 90, grade: "A-")
        ].joined(separator: ",") + "]"
        let canvas = FakeCanvas { request in
            request.url!.path() == "/api/v1/courses" ? .init(body: courses) : CheckFixture.reply(request)
        }
        let checks = try await canvas.client().checkGrades()
        try #require(checks.map(\.courseID) == [20, 21])

        #expect(checks[0].result == .matches) // the percent matches; letters aren't compared
        #expect(checks[0].letter == nil)
        #expect(checks[0].notes.contains { $0.contains("couldn't read") })
        #expect(checks[1].result == .matches)
        #expect(checks[1].letter == "A-")
        #expect(checks[1].notes.isEmpty)
    }

    @Test("Asks Canvas for totals, grading schemes and grading periods with the course list")
    func coursesRequest() async throws {
        let canvas = FakeCanvas(CheckFixture.reply)
        _ = try await canvas.client().checkGrades()
        let request = try #require(canvas.requests.first { $0.url?.path() == "/api/v1/courses" }?.url)
        let query = URLComponents(url: request, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(URLQueryItem(name: "enrollment_type", value: "student")))
        #expect(query.contains(URLQueryItem(name: "enrollment_state", value: "active")))
        #expect(query.filter { $0.name == "include[]" }.map(\.value) == ["total_scores", "grading_scheme", "current_grading_period_scores"])
    }

    @Test("A rejected token fails the whole check")
    func rejectedToken() async throws {
        let canvas = FakeCanvas { _ in .init(status: 401, body: #"{"errors":[{"message":"Invalid access token."}]}"#) }
        await #expect(throws: CanvasError.self) { try await canvas.client().checkGrades() }
    }

    @Test("The report lists every course, shows the working for differences, and counts them")
    func report() async throws {
        let canvas = FakeCanvas(CheckFixture.reply)
        let checks = try await canvas.client().checkGrades()
        let report = GradeCheck.report(checks)
        let lines = report.components(separatedBy: "\n")

        #expect(lines.contains("Matches   Matches  Canvas 85% B  engine 85% B"))
        #expect(lines.contains("DIFFERS   Off by a point  Canvas 86% B  engine 90% A-"))
        #expect(lines.contains("    Group 1: 9/10 (90%), dropped: Work 2"))
        #expect(lines.contains("No total  Hidden  Canvas none  engine 90% A-"))
        #expect(lines.contains("Failed    Broken: Canvas returned an error (500): Internal error."))
        #expect(lines.contains { $0.hasPrefix("    Note: The course weights its grading periods") })
        #expect(lines.contains("Matches   No scheme  Canvas 90%  engine 90%"))
        #expect(lines.contains("3 match, 3 differ, 2 with no Canvas total to compare, 1 couldn't be loaded."))
        #expect(!lines.contains { $0.contains("Group 1: 9/10 (90%), weight") }) // only differences show working

        // With details, every course shows its groups, with weights in a weighted course.
        let detailed = GradeCheck.report(checks, details: true).components(separatedBy: "\n")
        #expect(detailed.contains("    Group 1: 9/10 (90%), weight 50%"))
        #expect(detailed.contains("    Group 2: 8/10 (80%), weight 50%"))
    }
}
