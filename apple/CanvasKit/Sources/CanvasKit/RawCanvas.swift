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
///
/// The first fields are what the grade engine needs. The rest are only shown on screen, so
/// one of those in a shape the app doesn't expect is left out instead of failing the
/// assignment (and with it the course's grades).
struct RawAssignment: Decodable, Sendable {
    struct Submission: Decodable, Sendable {
        /// nil until it's graded, and while the grade isn't posted for you to see: Canvas
        /// leaves the score and grade out then, but still says "graded".
        let score: Double?
        let excused: Bool?
        let workflowState: String?

        /// As Canvas shows it: "86", "92%", "A-", "complete".
        let grade: String?
        let late: Bool?
        let missing: Bool?
        let submittedAt: String?
        /// When the grade was posted for you to see. nil while it's hidden.
        let postedAt: String?
        /// Points the late policy took off. The score already has them taken off.
        let pointsDeducted: Double?
        let attempt: Int?

        private enum CodingKeys: String, CodingKey {
            case score, excused, workflowState, grade, late, missing, submittedAt, postedAt, pointsDeducted, attempt
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            score = try c.decodeIfPresent(Double.self, forKey: .score)
            excused = try c.decodeIfPresent(Bool.self, forKey: .excused)
            workflowState = try c.decodeIfPresent(String.self, forKey: .workflowState)
            grade = c.soft(String.self, forKey: .grade)
            late = c.soft(Bool.self, forKey: .late)
            missing = c.soft(Bool.self, forKey: .missing)
            submittedAt = c.soft(String.self, forKey: .submittedAt)
            postedAt = c.soft(String.self, forKey: .postedAt)
            pointsDeducted = c.soft(Double.self, forKey: .pointsDeducted)
            attempt = c.soft(Int.self, forKey: .attempt)
        }
    }

    /// How the class did, when the instructor shows it and your own grade is posted.
    struct Statistics: Decodable, Sendable {
        let min: Double?
        let max: Double?
        let mean: Double?
        let median: Double?
        let lowerQ: Double?
        let upperQ: Double?
    }

    let id: Int
    let name: String?
    let pointsPossible: Double?
    let submissionTypes: [String]?
    let omitFromFinalGrade: Bool?
    let published: Bool?
    let submission: Lenient<Submission>?

    let position: Int?
    let assignmentGroupId: Int?
    let dueAt: String?
    let unlockAt: String?
    let lockAt: String?
    let htmlUrl: String?
    /// "points", "percent", "pass_fail", "letter_grade", "gpa_scale" or "not_graded".
    let gradingType: String?
    let allowedAttempts: Int?
    /// Present when the request includes "score_statistics".
    let scoreStatistics: Statistics?
    /// Only in the assignment's own request: assignment groups are asked to leave them out.
    let description: String?
    let rubric: [RawCriterion]?
    let rubricSettings: RawRubricSettings?

    private enum CodingKeys: String, CodingKey {
        case id, name, pointsPossible, submissionTypes, omitFromFinalGrade, published, submission
        case position, assignmentGroupId, dueAt, unlockAt, lockAt, htmlUrl, gradingType, allowedAttempts, scoreStatistics
        case description, rubric, rubricSettings
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        pointsPossible = try c.decodeIfPresent(Double.self, forKey: .pointsPossible)
        submissionTypes = try c.decodeIfPresent([String].self, forKey: .submissionTypes)
        omitFromFinalGrade = try c.decodeIfPresent(Bool.self, forKey: .omitFromFinalGrade)
        published = try c.decodeIfPresent(Bool.self, forKey: .published)
        submission = try c.decodeIfPresent(Lenient<Submission>.self, forKey: .submission)
        position = c.soft(Int.self, forKey: .position)
        assignmentGroupId = c.soft(Int.self, forKey: .assignmentGroupId)
        dueAt = c.soft(String.self, forKey: .dueAt)
        unlockAt = c.soft(String.self, forKey: .unlockAt)
        lockAt = c.soft(String.self, forKey: .lockAt)
        htmlUrl = c.soft(String.self, forKey: .htmlUrl)
        gradingType = c.soft(String.self, forKey: .gradingType)
        allowedAttempts = c.soft(Int.self, forKey: .allowedAttempts)
        scoreStatistics = c.soft(Statistics.self, forKey: .scoreStatistics)
        description = c.soft(String.self, forKey: .description)
        rubric = c.soft([RawCriterion].self, forKey: .rubric)
        rubricSettings = c.soft(RawRubricSettings.self, forKey: .rubricSettings)
    }
}

/// One row of a rubric: what's assessed, and the ratings it can get.
struct RawCriterion: Decodable, Sendable {
    struct Rating: Decodable, Sendable {
        let id: FlexibleID?
        let description: String?
        let longDescription: String?
        let points: Double?
    }

    /// Like "_4521" or "8226_6432". Your rubric marks are keyed by it.
    let id: FlexibleID
    let description: String?
    let longDescription: String?
    let points: Double?
    /// The instructor left this row out of the score.
    let ignoreForScoring: Bool?
    let ratings: [Rating]?
}

struct RawRubricSettings: Decodable, Sendable {
    let title: String?
    let pointsPossible: Double?
    let hideScoreTotal: Bool?
    let hidePoints: Bool?
}

/// Your submission for one assignment (`.../submissions/self`): the rubric marks and the
/// comments, which only come in this request.
struct RawSubmissionDetail: Decodable, Sendable {
    struct Assessment: Decodable, Sendable {
        let points: Double?
        let ratingId: FlexibleID?
        let comments: String?
    }

    struct Comment: Decodable, Sendable {
        struct Author: Decodable, Sendable {
            let displayName: String?
        }

        let id: Int
        let authorName: String?
        let author: Author?
        let comment: String?
        let createdAt: String?
    }

    /// Keyed by the rubric row's id. Canvas leaves it out while the grade isn't posted.
    let rubricAssessment: [String: Lenient<Assessment>]?
    let submissionComments: [Lenient<Comment>]?
}

extension KeyedDecodingContainer {
    /// The value, or nil when it's missing or has a shape the app doesn't expect. For fields
    /// that are only shown, so one odd value can't fail everything around it.
    func soft<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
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

    /// A file attached to the announcement. Its url downloads it from Canvas.
    struct Attachment: Decodable, Sendable {
        let id: Int
        let displayName: String?
        let filename: String?
        let url: String?
        let size: Int?
    }

    let id: Int
    let title: String
    let contextCode: String?
    let postedAt: String?
    let htmlUrl: String
    let message: String?
    let userName: String?
    let author: Author?
    /// "read" or "unread", for the Announcements page. It and the attachments are only shown,
    /// so an odd value there doesn't lose the announcement.
    let readState: String?
    let attachments: [Lenient<Attachment>]?

    enum CodingKeys: String, CodingKey {
        case id, title, contextCode, postedAt, htmlUrl, message, userName, author, readState, attachments
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        contextCode = try c.decodeIfPresent(String.self, forKey: .contextCode)
        postedAt = try c.decodeIfPresent(String.self, forKey: .postedAt)
        htmlUrl = try c.decode(String.self, forKey: .htmlUrl)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        userName = try c.decodeIfPresent(String.self, forKey: .userName)
        author = try c.decodeIfPresent(Author.self, forKey: .author)
        readState = c.soft(String.self, forKey: .readState)
        attachments = c.soft([Lenient<Attachment>].self, forKey: .attachments)
    }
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

// MARK: - Modules, pages and files

/// Why Canvas won't open something for you: the date it opens, the module it's waiting on, or
/// the date it closed. Canvas sends one of these, depending on the reason.
struct RawLockInfo: Decodable, Sendable {
    struct Module: Decodable, Sendable {
        let id: Int?
        let name: String?
    }

    let unlockAt: String?
    let lockAt: String?
    let contextModule: Lenient<Module>?
}

struct RawModule: Decodable, Sendable {
    let id: Int
    let name: String
    let position: Int?
    let unlockAt: String?
    let requireSequentialProgress: Bool?
    /// "all" or "one".
    let requirementType: String?
    let prerequisiteModuleIds: [Int]?
    /// Your progress: "locked", "unlocked", "started" or "completed". Only for students.
    let state: String?
    let itemsCount: Int?
    /// Left out when the module has more than 100 items. They load on their own then.
    var items: [Lenient<RawModuleItem>]?

    enum CodingKeys: String, CodingKey {
        case id, name, position, unlockAt, requireSequentialProgress, requirementType, prerequisiteModuleIds, state, itemsCount, items
    }

    // Everything but the id and name is only shown, so an odd value doesn't lose the module.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        position = c.soft(Int.self, forKey: .position)
        unlockAt = c.soft(String.self, forKey: .unlockAt)
        requireSequentialProgress = c.soft(Bool.self, forKey: .requireSequentialProgress)
        requirementType = c.soft(String.self, forKey: .requirementType)
        prerequisiteModuleIds = c.soft([Int].self, forKey: .prerequisiteModuleIds)
        state = c.soft(String.self, forKey: .state)
        itemsCount = c.soft(Int.self, forKey: .itemsCount)
        items = c.soft([Lenient<RawModuleItem>].self, forKey: .items)
    }
}

struct RawModuleItem: Decodable, Sendable {
    struct Requirement: Decodable, Sendable {
        /// "must_view", "must_submit", "must_contribute", "min_score", "min_percentage" or "must_mark_done".
        let type: String?
        let minScore: Double?
        let minPercentage: Double?
        /// Only for students.
        let completed: Bool?

        enum CodingKeys: String, CodingKey {
            case type, minScore, minPercentage, completed
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = c.soft(String.self, forKey: .type)
            // Scores can come as text.
            minScore = c.soft(Double.self, forKey: .minScore) ?? c.soft(String.self, forKey: .minScore).flatMap(Double.init)
            minPercentage = c.soft(Double.self, forKey: .minPercentage) ?? c.soft(String.self, forKey: .minPercentage).flatMap(Double.init)
            completed = c.soft(Bool.self, forKey: .completed)
        }
    }

    /// From the assignment, page or file the item points to.
    struct Details: Decodable, Sendable {
        let dueAt: String?
        let pointsPossible: Double?
        let lockedForUser: Bool?
        let lockInfo: Lenient<RawLockInfo>?

        enum CodingKeys: String, CodingKey {
            case dueAt, pointsPossible, lockedForUser, lockInfo
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            dueAt = c.soft(String.self, forKey: .dueAt)
            pointsPossible = c.soft(Double.self, forKey: .pointsPossible)
            lockedForUser = c.soft(Bool.self, forKey: .lockedForUser)
            lockInfo = c.soft(Lenient<RawLockInfo>.self, forKey: .lockInfo)
        }
    }

    let id: Int
    let title: String?
    /// "Assignment", "Quiz", "Discussion", "Page", "File", "ExternalUrl", "ExternalTool" or "SubHeader".
    let type: String?
    let position: Int?
    let indent: Int?
    /// The assignment's id for an assignment. Pages have `pageUrl` instead.
    let contentId: Int?
    let pageUrl: String?
    /// The item in Canvas, in its module.
    let htmlUrl: String?
    /// Where a link item goes.
    let externalUrl: String?
    let completionRequirement: Lenient<Requirement>?
    let contentDetails: Lenient<Details>?
}

struct RawWikiPage: Decodable, Sendable {
    /// The page's name in its address ("lab-safety"). Canvas uses it instead of an id.
    let url: String
    let title: String?
    let updatedAt: String?
    let frontPage: Bool?
    let htmlUrl: String?
    /// Only when one page is asked for, and not while it's locked for you.
    let body: String?
    let lockedForUser: Bool?
    let lockInfo: Lenient<RawLockInfo>?
}

struct RawFolder: Decodable, Sendable {
    let id: Int
    let name: String?
    /// nil for the course's top folder.
    let parentFolderId: Int?
    let updatedAt: String?
    let position: Int?
    let lockedForUser: Bool?
    let hiddenForUser: Bool?
    let unlockAt: String?
    let lockAt: String?
}

struct RawFile: Decodable, Sendable {
    let id: Int
    let folderId: Int?
    let displayName: String?
    let filename: String?
    let size: Int?
    let modifiedAt: String?
    let updatedAt: String?
    /// Canvas's kind of file: "pdf", "doc", "ppt", "image", "video"…
    let mimeClass: String?
    let lockedForUser: Bool?
    let hiddenForUser: Bool?
    let lockInfo: Lenient<RawLockInfo>?
}
