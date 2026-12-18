import Foundation
import Testing
@testable import CanvasKit

@Suite("Grading scheme")
struct GradingSchemeTests {
    @Test("Canvas's default scheme, at and just under each boundary")
    func defaultScheme() {
        let scheme = GradingScheme.canvasDefault
        let expected: [(Double, String)] = [
            (120, "A"), (100, "A"), (94, "A"), (93.99, "A-"), (90, "A-"), (89.99, "B+"),
            (87, "B+"), (84, "B"), (80, "B-"), (79.99, "C+"), (74, "C"), (70, "C-"),
            (67, "D+"), (64, "D"), (61, "D-"), (60.99, "F"), (0, "F"), (-5, "F")
        ]
        for (percent, letter) in expected {
            #expect(scheme.letter(for: percent) == letter, "\(percent)")
        }
    }

    @Test("Rounds the percent to 4 places first, as Canvas does")
    func roundsPercent() {
        #expect(GradingScheme.canvasDefault.letter(for: 89.99995) == "A-")
        #expect(GradingScheme.canvasDefault.letter(for: 89.99994) == "B+")
    }

    @Test("Minimums are compared at 4 significant digits, so 0.545 means 54.5")
    func minimumPrecision() {
        // 0.545 × 100 is 54.50000000000001 in floating point.
        let scheme = GradingScheme([GradingScheme.Row("Pass", from: 0.545), GradingScheme.Row("Fail", from: 0)])
        #expect(scheme.letter(for: 54.5) == "Pass")
        #expect(scheme.letter(for: 54.49) == "Fail")
    }

    @Test("Rows can come in any order")
    func unsorted() {
        let scheme = GradingScheme([GradingScheme.Row("F", from: 0), GradingScheme.Row("A", from: 0.9), GradingScheme.Row("B", from: 0.8)])
        #expect(scheme.rows.map(\.name) == ["A", "B", "F"])
        #expect(scheme.letter(for: 85) == "B")
    }

    @Test("Below every row: the lowest row")
    func belowEveryRow() {
        let scheme = GradingScheme([GradingScheme.Row("Pass", from: 0.6), GradingScheme.Row("Fail", from: 0.3)])
        #expect(scheme.letter(for: 10) == "Fail")
    }

    @Test("No rows, or no number: no letter")
    func noLetter() {
        #expect(GradingScheme([]).letter(for: 50) == nil)
        #expect(GradingScheme.canvasDefault.letter(for: .nan) == nil)
    }
}
