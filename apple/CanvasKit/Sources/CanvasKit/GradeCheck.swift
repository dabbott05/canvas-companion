import Foundation

// A debug check for the grade engine (#5): works out each course's grade from its assignments
// and compares it with the total Canvas shows. `swift run grade-check` prints it. It only
// reads from Canvas.

/// One course's grade from the engine, next to the total Canvas shows.
public struct GradeCheck: Sendable, Identifiable {
    public enum Result: Sendable, Equatable {
        /// The engine's percent, and letter when Canvas shows one, are the same as Canvas's.
        case matches
        /// They aren't. `notes` may say why.
        case differs
        /// Canvas doesn't show a total to compare with: the course hides it, or nothing's
        /// graded yet.
        case noCanvasTotal
        /// The course's grades couldn't be loaded.
        case failed(String)
    }

    public var id: Int { courseID }
    public let courseID: Int
    public let courseName: String
    public var canvasPercent: Double?
    public var canvasLetter: String?
    public var percent: Double?
    public var letter: String?
    /// The engine's input and working, for looking into a difference.
    public var book: GradeBook?
    public var grade: CourseGrade?
    /// Things about the course that can explain a difference.
    public var notes: [String] = []
    public var result: Result
}

extension CanvasClient {
    /// Checks the grade engine against Canvas for every active course you're a student in.
    /// One course failing to load doesn't stop the others.
    public func checkGrades() async throws(CanvasError) -> [GradeCheck] {
        let courses: [RawCourse] = try await getAll("/api/v1/courses", query: [
            URLQueryItem(name: "enrollment_state", value: "active"),
            URLQueryItem(name: "enrollment_type", value: "student")
        ] + repeated("include[]", ["total_scores", "grading_scheme", "current_grading_period_scores"]))
        let shown = courses.filter { $0.accessRestrictedByDate != true && !($0.name ?? "").isEmpty }

        do {
            return try await mapLimit(shown, limit: 4) { course in
                do throws(CanvasError) {
                    let book = try await gradeBook(courseID: course.id, weightedGroups: course.applyAssignmentGroupWeights ?? false)
                    return GradeCheck(course: course, book: book)
                } catch {
                    if error.isCancelled { throw error }
                    return GradeCheck(course: course, failure: error.message)
                }
            }
        } catch let error as CanvasError {
            throw error
        } catch {
            throw .cancelled
        }
    }
}

extension GradeCheck {
    /// Compares the engine's grade for `book` with the total Canvas shows for `course`.
    init(course: RawCourse, book: GradeBook) {
        let enrollment = course.enrollments?.first { $0.type == "student" } ?? course.enrollments?.first
        var notes = Self.notes(course)
        let usesPoints = course.pointsBasedGradingScheme == true
        if usesPoints {
            notes.append("The course uses a points-based grading scheme, which the engine doesn't handle yet, so letters aren't compared.")
        }
        // Canvas sends its default scheme even for courses that don't use one, and shows no
        // letter for those.
        let usesScheme = !usesPoints && course.gradingStandardId != nil
        let scheme = usesScheme ? course.gradingScheme?.value.map(GradingScheme.init(canvas:)) : nil
        if usesScheme, course.gradingScheme != nil, scheme == nil {
            notes.append("Canvas sent a grading scheme the engine couldn't read, so letters aren't compared.")
        }

        let grade = book.grade(.current)
        let letter = grade.percent.flatMap { percent in scheme?.letter(for: percent) }
        let canvasPercent = course.hideFinalGrades == true ? nil : enrollment?.computedCurrentScore
        let canvasLetter = course.hideFinalGrades == true ? nil : enrollment?.computedCurrentGrade

        let result: Result
        if let canvasPercent {
            let samePercent = grade.percent.map { abs($0 - canvasPercent) < 0.005 } ?? false
            // Letters are only compared when Canvas shows one and the scheme is one the engine handles.
            let sameLetter = canvasLetter == nil || scheme == nil || letter == canvasLetter
            result = samePercent && sameLetter ? .matches : .differs
        } else {
            result = .noCanvasTotal
        }

        self.init(
            courseID: course.id,
            courseName: Self.name(course),
            canvasPercent: canvasPercent,
            canvasLetter: canvasLetter,
            percent: grade.percent,
            letter: letter,
            book: book,
            grade: grade,
            notes: notes,
            result: result
        )
    }

    init(course: RawCourse, failure: String) {
        self.init(courseID: course.id, courseName: Self.name(course), notes: Self.notes(course), result: .failed(failure))
    }

    private static func name(_ course: RawCourse) -> String {
        course.name ?? course.courseCode ?? "Course \(course.id)"
    }

    private static func notes(_ course: RawCourse) -> [String] {
        course.hasWeightedGradingPeriods == true
            ? ["The course weights its grading periods, which the engine doesn't handle yet (#8)."]
            : []
    }
}

// MARK: - Report

extension GradeCheck {
    /// The check as text, one course to a line, then a count. A course that differs also
    /// shows how each assignment group adds up, and with `details` every course does.
    public static func report(_ checks: [GradeCheck], details: Bool = false) -> String {
        var lines: [String] = []
        for check in checks {
            lines.append(check.summaryLine)
            for note in check.notes {
                lines.append("    Note: \(note)")
            }
            if details || check.result == .differs {
                lines += check.groupLines.map { "    \($0)" }
            }
        }
        let count = { (result: (Result) -> Bool) in checks.count { result($0.result) } }
        let matches = count { $0 == .matches }
        let differs = count { $0 == .differs }
        let noTotal = count { $0 == .noCanvasTotal }
        let failed = count { if case .failed = $0 { true } else { false } }
        var summary = "\(matches) match, \(differs) differ"
        if noTotal > 0 { summary += ", \(noTotal) with no Canvas total to compare" }
        if failed > 0 { summary += ", \(failed) couldn't be loaded" }
        lines.append("")
        lines.append(summary + ".")
        if differs > 0 {
            lines.append("A teacher can also override a course's final grade, and Canvas then shows that instead.")
        }
        return lines.joined(separator: "\n")
    }

    /// "Matches  BIO 201: Cell Biology  Canvas 88.42% B+  engine 88.42% B+"
    var summaryLine: String {
        let label = switch result {
        case .matches: "Matches "
        case .differs: "DIFFERS "
        case .noCanvasTotal: "No total"
        case .failed: "Failed  "
        }
        if case .failed(let message) = result {
            return "\(label)  \(courseName): \(message)"
        }
        return "\(label)  \(courseName)  Canvas \(Self.describe(canvasPercent, canvasLetter))  engine \(Self.describe(percent, letter))"
    }

    /// Each assignment group: points, percent, weight, and what the drop rules left out.
    var groupLines: [String] {
        guard let book, let grade else { return [] }
        return zip(book.groups, grade.groups).map { group, result in
            var line = "\(group.name): \(Self.number(result.score))/\(Self.number(result.possible))"
            line += result.percent.map { " (\(Self.number($0))%)" } ?? " (no grade)"
            if book.weightedGroups { line += ", weight \(Self.number(group.weight))%" }
            let dropped = group.assignments.filter { result.dropped.contains($0.id) }.map { $0.name.isEmpty ? "#\($0.id)" : $0.name }
            if !dropped.isEmpty { line += ", dropped: \(dropped.joined(separator: ", "))" }
            return line
        }
    }

    private static func describe(_ percent: Double?, _ letter: String?) -> String {
        guard let percent else { return "none" }
        return "\(number(percent))%" + (letter.map { " \($0)" } ?? "")
    }

    /// 88.42, 90, 0.5: no trailing zeros.
    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...4)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }
}
