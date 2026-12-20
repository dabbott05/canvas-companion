import Foundation
import Testing
@testable import CanvasKit

/// The mock Canvas's grades (`scripts/mock-grades.json`), which its server serves to both apps.
/// Canvas's own grade code gives the totals in that file for its assignments, so the engine
/// has to as well.
@Suite("Mock Canvas grades")
struct MockGradesTests {
    struct MockGrades: Decodable {
        struct Course: Decodable {
            let id: Int
            let applyAssignmentGroupWeights: Bool
            let gradingStandardId: Int?
            let gradingScheme: String?
            let enrollment: RawCourse.Enrollment
            let assignmentGroups: [RawGroup]
        }

        let gradingSchemes: [String: [RawSchemeRow]]
        let courses: [Course]
    }

    static let fileURL = URL(filePath: #filePath)
        .deletingLastPathComponent() // CanvasKitTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // CanvasKit
        .deletingLastPathComponent() // apple
        .deletingLastPathComponent() // repository root
        .appending(path: "scripts/mock-grades.json")

    static func load() throws -> MockGrades {
        try CanvasJSON.decoder().decode(MockGrades.self, from: Data(contentsOf: fileURL))
    }

    @Test("The engine gives the total and letter Canvas shows for every mock course")
    func matchesCanvas() throws {
        let mock = try Self.load()
        var checked = 0
        for course in mock.courses {
            guard let canvasPercent = course.enrollment.computedCurrentScore else { continue }
            let book = GradeBook(weightedGroups: course.applyAssignmentGroupWeights, groups: course.assignmentGroups)
            let percent = book.grade(.current).percent
            #expect(percent == canvasPercent, "course \(course.id)")
            let scheme = course.gradingScheme.flatMap { mock.gradingSchemes[$0] }.map(GradingScheme.init(canvas:))
            #expect((course.gradingStandardId == nil) == (scheme == nil), "course \(course.id)")
            #expect(percent.flatMap { scheme?.letter(for: $0) } == course.enrollment.computedCurrentGrade, "course \(course.id)")
            checked += 1
        }
        #expect(checked == 4)
    }

    @Test("The mock data covers the rules: drops, never drop, excused, ungraded, waiting for review, not counted, extra credit")
    func coversTheRules() throws {
        let mock = try Self.load()
        let books = mock.courses.map { GradeBook(weightedGroups: $0.applyAssignmentGroupWeights, groups: $0.assignmentGroups) }
        let assignments = books.flatMap(\.groups).flatMap(\.assignments)
        #expect(books.contains { $0.weightedGroups } && books.contains { !$0.weightedGroups })
        #expect(books.flatMap(\.groups).contains { $0.dropLowest > 0 && !$0.neverDrop.isEmpty })
        #expect(assignments.contains { $0.excused })
        #expect(assignments.contains { $0.score == nil && !$0.excused && $0.counts })
        #expect(assignments.contains { $0.pendingReview })
        #expect(assignments.contains { !$0.counts })
        #expect(assignments.contains { $0.pointsPossible == 0 && ($0.score ?? 0) > 0 && $0.counts })

        // MATH 241 hides its total from students, but the engine still works it out.
        let math = try #require(mock.courses.first { $0.id == 104 })
        let grade = GradeBook(weightedGroups: true, groups: math.assignmentGroups).grade()
        #expect(grade.percent == 79.66)
        #expect(grade.dropped == [6423, 6424]) // never drops Quiz 1, the lowest
    }
}
