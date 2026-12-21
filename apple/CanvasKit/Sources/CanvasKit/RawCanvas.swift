import Foundation

// Raw Canvas responses: only the fields the dashboard reads. Ported from the Raw* types in
// src/main/dashboard.ts. CanvasJSON.decoder() turns Canvas's snake_case keys into these
// camelCase names (html_url → htmlUrl). Dates stay strings and go through parseCanvasDate,
// so one odd date drops that value instead of failing the whole list.

struct RawCourse: Decodable, Sendable {
    struct Term: Decodable, Sendable {
        let name: String?
        let endAt: String?
    }

    struct Enrollment: Decodable, Sendable {
        let type: String?
        let computedCurrentScore: Double?
        let computedCurrentGrade: String?
    }

    let id: Int
    let name: String?
    let courseCode: String?
    let accessRestrictedByDate: Bool?
    let hideFinalGrades: Bool?
    let applyAssignmentGroupWeights: Bool?
    let syllabusBody: String?
    let term: Term?
    let endAt: String?
    let restrictEnrollmentsToCourseDates: Bool?
    /// Present when the request includes "favorites": the course is starred in Canvas.
    let isFavorite: Bool?
    let enrollments: [Enrollment]?
    /// Set when the course uses a grading scheme: 0 for Canvas's default, or the scheme's id.
    let gradingStandardId: Int?
    /// Present when the request includes "grading_scheme": the course's scheme, or Canvas's
    /// default when it doesn't use one (so check `gradingStandardId` first). Nil inside when a
    /// row can't be read: then there's no scheme to go by, but the rest of the course still loads.
    let gradingScheme: Lenient<[RawSchemeRow]>?
    let pointsBasedGradingScheme: Bool?
    /// Present when the request includes "current_grading_period_scores".
    let hasGradingPeriods: Bool?
    let hasWeightedGradingPeriods: Bool?
}

/// A grading scheme row, like ["A-", 0.9]. Canvas sends these as two-item lists, and as
/// objects with a name and value in some places, so both are read.
struct RawSchemeRow: Decodable, Sendable {
    let name: String
    let value: Double

    private enum Keys: String, CodingKey { case name, value }

    init(from decoder: any Decoder) throws {
        if var pair = try? decoder.unkeyedContainer() {
            name = try pair.decode(String.self)
            value = try pair.decode(Double.self)
        } else {
            let object = try decoder.container(keyedBy: Keys.self)
            name = try object.decode(String.self, forKey: .name)
            value = try object.decode(Double.self, forKey: .value)
        }
    }
}

struct RawGroup: Decodable, Sendable {
    struct Rules: Decodable, Sendable {
        let dropLowest: Int?
        let dropHighest: Int?
        /// Assignment ids the drop rules never drop.
        let neverDrop: [FlexibleID]?
    }

    let id: Int
    let name: String
    let position: Int?
    let groupWeight: Double?
    let rules: Rules?
    /// Present when the request includes "assignments".
    let assignments: [RawAssignment]?
}

/// An assignment in an assignment group, with your submission when the request includes
/// "submission".
struct RawAssignment: Decodable, Sendable {
    struct Submission: Decodable, Sendable {
        /// nil until it's graded, and while the grade isn't posted for you to see.
        let score: Double?
        let excused: Bool?
        let workflowState: String?
    }

    let id: Int
    let name: String?
    let pointsPossible: Double?
    let submissionTypes: [String]?
    let omitFromFinalGrade: Bool?
    let published: Bool?
    let submission: Lenient<Submission>?
}

struct RawPlannerItem: Decodable, Sendable {
    struct Plannable: Decodable, Sendable {
        let title: String?
        let name: String?
        let dueAt: String?
        let todoDate: String?
        let startAt: String?
        let pointsPossible: Double?
    }

    struct Submissions: Decodable, Sendable {
        let submitted: Bool?
        let graded: Bool?
        let late: Bool?
        let missing: Bool?
        let excused: Bool?
    }

    let plannableId: FlexibleID
    let plannableType: String
    let plannableDate: String?
    let courseId: Int?
    let contextName: String?
    let htmlUrl: String?
    let plannable: Plannable?
    /// Canvas sends `false` instead of an object for items that take no submission.
    let submissions: Lenient<Submissions>?
    let plannerOverride: RawPlannerOverride?
}

struct RawPlannerOverride: Decodable, Sendable {
    let markedComplete: Bool?
}

struct RawMissing: Decodable, Sendable {
    let id: Int
    let name: String
    let courseId: Int
    let dueAt: String?
    let pointsPossible: Double?
    let htmlUrl: String
    let plannerOverride: RawPlannerOverride?
}

struct RawAnnouncement: Decodable, Sendable {
    struct Author: Decodable, Sendable {
        let displayName: String?
    }

    let id: Int
    let title: String
    let contextCode: String?
    let postedAt: String?
    let htmlUrl: String
    let message: String?
    let userName: String?
    let author: Author?
}

struct RawTab: Decodable, Sendable {
    let id: String
    let label: String
    let htmlUrl: String?
    let position: Int?
    /// Only sent when it's true.
    let hidden: Bool?
    /// Who sees it: "public", "members", "admins" or "none".
    let visibility: String?
}

struct RawCourseUser: Decodable, Sendable {
    struct Enrollment: Decodable, Sendable {
        let type: String?
    }

    let id: Int
    let name: String
    let enrollments: [Enrollment]?
}

struct RawColors: Decodable, Sendable {
    /// Keyed by context, like "course_101". Dictionary keys aren't touched by the snake_case conversion.
    var customColors: [String: String]?
}

/// An id Canvas sends as a number or a string.
struct FlexibleID: Decodable, Sendable, CustomStringConvertible {
    let description: String

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) {
            description = String(number)
        } else {
            description = try container.decode(String.self)
        }
    }
}

/// A value that's nil when Canvas sends something of another shape, instead of failing the decode.
struct Lenient<Value: Decodable & Sendable>: Decodable, Sendable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

/// Reads a Canvas timestamp, with or without fractional seconds. Nil for anything else.
func parseCanvasDate(_ text: String?) -> Date? {
    guard let text, !text.isEmpty else { return nil }
    if let date = try? Date(text, strategy: .iso8601) { return date }
    return try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
}
