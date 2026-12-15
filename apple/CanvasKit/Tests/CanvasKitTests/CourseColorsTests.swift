import Foundation
import Testing
@testable import CanvasKit

func course(
    _ id: Int,
    color: String? = nil,
    shown: Bool = true,
    dueThisWeek: Int = 0
) -> CourseSummary {
    CourseSummary(
        id: id, name: "Course \(id)", code: "C\(id)", term: nil, color: color, url: URL(string: "https://canvas.example.edu/courses/\(id)")!,
        score: nil, grade: nil, gradesHidden: false, weighted: false, groups: [], syllabus: .none, dueThisWeek: dueThisWeek,
        missingCount: 0, starred: shown, ended: false, shownByDefault: shown
    )
}

@Suite("Course colors")
struct CourseColorsTests {
    @Test("Keeps the colors picked in Canvas")
    func canvasColors() {
        #expect(CourseColors.assign([course(1, color: "#2E7D32"), course(2, color: "#C2410C")]) == [1: "#2E7D32", 2: "#C2410C"])
    }

    @Test("Gives the rest palette colors that don't look like the picked ones")
    func fallbacks() {
        // Course 1 took the first palette blue, so the others skip it.
        let colors = CourseColors.assign([course(1, color: "#3b6fd8"), course(2), course(3)])
        #expect(colors == [1: "#3b6fd8", 2: "#c2410c", 3: "#0f8a6a"])
    }

    @Test("With every palette hue taken, still gives each course a color")
    func paletteExhausted() {
        let taken = CourseColors.palette.enumerated().map { course($0.offset + 100, color: $0.element) }
        let colors = CourseColors.assign(taken + [course(3), course(9)])
        #expect(colors[3] == CourseColors.palette[3])
        #expect(colors[9] == CourseColors.palette[1])
    }

    @Test("Hue and RGB from hex")
    func hue() throws {
        #expect(CourseColors.hue("#ff0000") == 0)
        #expect(CourseColors.hue("00FF00") == 120)
        #expect(CourseColors.hue("#0000ff") == 240)
        #expect(CourseColors.hue("#808080") == nil) // gray
        #expect(CourseColors.hue("red") == nil)
        let rgb = try #require(CourseColors.rgb("#336699"))
        #expect(rgb.red == 0.2 && rgb.green == 0.4 && rgb.blue == 0.6)
        #expect(CourseColors.rgb("#12345") == nil)
        #expect(CourseColors.rgb("#12345g") == nil)
    }
}
