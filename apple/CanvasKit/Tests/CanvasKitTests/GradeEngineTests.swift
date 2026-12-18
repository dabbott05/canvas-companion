import Foundation
import Testing
@testable import CanvasKit

/// An assignment worth `points`, with `score` (nil: not graded yet).
func work(
    _ id: Int,
    _ score: Double?,
    of points: Double,
    excused: Bool = false,
    pendingReview: Bool = false,
    counts: Bool = true
) -> GradeBook.Assignment {
    GradeBook.Assignment(id: id, pointsPossible: points, score: score, excused: excused, pendingReview: pendingReview, counts: counts)
}

func gradeGroup(
    _ id: Int,
    weight: Double = 0,
    dropLowest: Int = 0,
    dropHighest: Int = 0,
    neverDrop: Set<Int> = [],
    _ assignments: GradeBook.Assignment...
) -> GradeBook.Group {
    GradeBook.Group(id: id, name: "Group \(id)", weight: weight, dropLowest: dropLowest, dropHighest: dropHighest, neverDrop: neverDrop, assignments: assignments)
}

/// A course where every point counts the same.
func pointsCourse(_ groups: GradeBook.Group...) -> GradeBook {
    GradeBook(weightedGroups: false, groups: groups)
}

/// A course with weighted assignment groups.
func weightedCourse(_ groups: GradeBook.Group...) -> GradeBook {
    GradeBook(weightedGroups: true, groups: groups)
}

@Suite("Grade engine")
struct GradeEngineTests {
    @Test("Points: every point counts the same, and group weights are ignored")
    func points() {
        let course = pointsCourse(
            gradeGroup(1, weight: 90, work(1, 9, of: 10), work(2, 8, of: 10)),
            gradeGroup(2, weight: 10, work(3, 80, of: 100))
        )
        let grade = course.grade()
        #expect(grade.percent == 80.83) // 97 of 120
        #expect(grade.groups.map(\.percent) == [85, 80])
        #expect(grade.groups.map(\.score) == [17, 80])
        #expect(grade.groups.map(\.possible) == [20, 100])
    }

    @Test("Weighted: each group's percent times its weight")
    func weighted() {
        let course = weightedCourse(
            gradeGroup(1, weight: 40, work(1, 9, of: 10), work(2, 8, of: 10)),
            gradeGroup(2, weight: 60, work(3, 80, of: 100))
        )
        #expect(course.grade().percent == 82) // 85% × 40 + 80% × 60
    }

    @Test("Weighted: a group with nothing graded is left out, and the rest scaled up to 100")
    func weightedEmptyGroup() {
        let course = weightedCourse(
            gradeGroup(1, weight: 40, work(1, 17, of: 20)),
            gradeGroup(2, weight: 60, work(2, nil, of: 100))
        )
        #expect(course.grade(.current).percent == 85)
        #expect(course.grade(.final).percent == 34) // the ungraded exam counts as zero
    }

    @Test("Weighted: weights under 100 are scaled up, and over 100 aren't scaled down")
    func weightTotals() {
        let under = weightedCourse(
            gradeGroup(1, weight: 30, work(1, 17, of: 20)),
            gradeGroup(2, weight: 30, work(2, 80, of: 100))
        )
        #expect(under.grade().percent == 82.5)

        let over = weightedCourse(
            gradeGroup(1, weight: 100, work(1, 17, of: 20)),
            gradeGroup(2, weight: 10, work(2, 5, of: 5))
        )
        #expect(over.grade().percent == 95) // 85, plus 10 extra credit
    }

    @Test("Excused work is left out, even of the final grade")
    func excused() {
        let course = pointsCourse(gradeGroup(1, work(1, 9, of: 10), work(2, nil, of: 10, excused: true), work(3, 0, of: 10, excused: true)))
        #expect(course.grade(.current).percent == 90)
        #expect(course.grade(.final).percent == 90)
    }

    @Test("Work not graded yet: left out of the current grade, zero in the final grade")
    func ungraded() {
        let course = pointsCourse(gradeGroup(1, work(1, 9, of: 10), work(2, nil, of: 10)))
        #expect(course.grade(.current).percent == 90)
        #expect(course.grade(.final).percent == 45)
    }

    @Test("A score waiting for review counts in the final grade, but not the current one")
    func pendingReview() {
        let course = pointsCourse(gradeGroup(1, work(1, 9, of: 10), work(2, 5, of: 10, pendingReview: true)))
        #expect(course.grade(.current).percent == 90)
        #expect(course.grade(.final).percent == 70)
    }

    @Test("Work Canvas doesn't count is left out of both grades")
    func notCounted() {
        let course = pointsCourse(gradeGroup(1, work(1, 9, of: 10), work(2, 0, of: 10, counts: false), work(3, nil, of: 10, counts: false)))
        #expect(course.grade(.current).percent == 90)
        #expect(course.grade(.final).percent == 90)
    }

    @Test("Extra credit: a group can go over 100%, and 0-point work adds points")
    func extraCredit() {
        let course = pointsCourse(gradeGroup(1, work(1, 9, of: 10), work(2, 2, of: 0)))
        let grade = course.grade()
        #expect(grade.percent == 110)
        #expect(grade.groups[0].percent == 110)
    }

    @Test("Weighted: a group that's only 0-point extra credit doesn't count, as in Canvas")
    func weightedExtraCreditGroup() {
        let course = weightedCourse(
            gradeGroup(1, weight: 100, work(1, 9, of: 10)),
            gradeGroup(2, weight: 5, work(2, 3, of: 0))
        )
        #expect(course.grade().percent == 90)
        #expect(course.grade().groups[1].percent == nil)
    }

    @Test("Nothing graded yet: no grade")
    func nothingGraded() {
        #expect(pointsCourse(gradeGroup(1, work(1, nil, of: 10))).grade().percent == nil)
        #expect(weightedCourse(gradeGroup(1, weight: 100, work(1, nil, of: 10))).grade().percent == nil)
        #expect(pointsCourse(gradeGroup(1)).grade(.final).percent == nil)
        #expect(pointsCourse().grade().percent == nil)
        // With everything counted, the ungraded work is a zero.
        #expect(pointsCourse(gradeGroup(1, work(1, nil, of: 10))).grade(.final).percent == 0)
    }

    @Test("Rounds half up to 2 places in decimals, as Canvas does")
    func rounding() {
        // 17.999 of 20 is exactly 89.995%, which rounds up to 90 (an A-, not a B+). In
        // floating point it would be 89.99499999999999 and round down to 89.99.
        let group = gradeGroup(1, weight: 100, work(1, 17.999, of: 20))
        #expect(weightedCourse(group).grade().percent == 90)
        #expect(pointsCourse(group).grade().percent == 90)
        #expect(pointsCourse(group).grade().groups[0].percent == 90)
        #expect(pointsCourse(gradeGroup(1, work(1, 7.125, of: 100))).grade().percent == 7.13)
        #expect(GradingScheme.canvasDefault.letter(for: 90) == "A-")
        #expect(GradingScheme.canvasDefault.letter(for: 89.99) == "B+")

        #expect(pointsCourse(gradeGroup(1, work(1, 1, of: 3))).grade().percent == 33.33)
        #expect(pointsCourse(gradeGroup(1, work(1, 2, of: 3))).grade().percent == 66.67)
        #expect(weightedCourse(gradeGroup(1, weight: 100, work(1, 2, of: 3))).grade().percent == 66.67)
    }

    @Test("A score or points value that isn't a number counts as 0")
    func notANumber() {
        let course = pointsCourse(gradeGroup(1, work(1, 9, of: 10), work(2, .nan, of: 10), work(3, 5, of: .infinity)))
        #expect(course.grade().percent == 70) // 14 of 20
    }
}
