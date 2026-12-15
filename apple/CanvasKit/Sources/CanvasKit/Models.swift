import Foundation

// The dashboard's data, ported from src/shared/types.ts. These are the app's own shapes,
// not raw Canvas responses: the dashboard builder fills them in from Canvas.
//
// The JSON keys match the TypeScript types exactly (`courseId`, `baseUrl`), so both apps read
// the same JSON, including the shared sample in src/renderer/src/dev/sample-dashboard.json.

/// The signed-in Canvas user (`GET /api/v1/users/self`).
public struct CanvasUser: Codable, Sendable, Hashable, Identifiable {
    public let id: Int
    public let name: String?
    public let shortName: String?

    public init(id: Int, name: String?, shortName: String?) {
        self.id = id
        self.name = name
        self.shortName = shortName
    }

    /// What to call the user in a greeting.
    public var displayName: String {
        [shortName, name].compactMap { $0 }.first { !$0.isEmpty } ?? "there"
    }
}

public struct GradeGroup: Codable, Sendable, Hashable {
    public var name: String
    /// Percent of the course grade. Only meaningful when the course is weighted.
    public var weight: Double?
    public var dropLowest: Int
    public var dropHighest: Int
}

/// How the syllabus shows up in Canvas: written on the Syllabus page, a link to a file, or missing.
public enum SyllabusKind: String, Codable, Sendable {
    case text, file, none
}

public struct CourseSummary: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var name: String
    public var code: String
    public var term: String?
    /// The color picked in Canvas, as "#RRGGBB".
    public var color: String?
    public var url: URL
    /// Current score in percent, over graded work only.
    public var score: Double?
    /// Letter grade, if the course has a grading scheme.
    public var grade: String?
    public var gradesHidden: Bool
    /// True when the course uses weighted assignment groups (categories).
    public var weighted: Bool
    public var groups: [GradeGroup]
    public var syllabus: SyllabusKind
    public var dueThisWeek: Int
    public var missingCount: Int
    /// Starred (favorited) in Canvas.
    public var starred: Bool
    /// The course's (or its term's) end date has passed.
    public var ended: Bool
    /// Shown unless you choose to see all courses.
    public var shownByDefault: Bool
}

/// How the default course list was picked: courses starred in Canvas, or, when nothing
/// (or everything) is starred, courses that haven't ended.
public enum CourseSelection: String, Codable, Sendable {
    case starred, current
}

public enum ItemKind: String, Codable, Sendable {
    case assignment, quiz, discussion, page, event, note, other
    case peerReview = "peer_review"
}

public struct ItemStatus: Codable, Sendable, Hashable {
    public var submitted: Bool
    public var graded: Bool
    public var late: Bool
    public var missing: Bool
    public var excused: Bool
    public var markedDone: Bool

    /// Still needs doing: not submitted, graded, excused or marked done.
    public var isOpen: Bool { !submitted && !excused && !markedDone && !graded }
}

public struct DueItem: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var kind: ItemKind
    public var title: String
    public var courseID: Int?
    public var courseName: String
    public var dueAt: Date
    public var points: Double?
    public var url: URL?
    public var status: ItemStatus

    enum CodingKeys: String, CodingKey {
        case id, kind, title, courseName, dueAt, points, url, status
        case courseID = "courseId"
    }
}

public struct MissingItem: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var title: String
    public var courseID: Int
    public var courseName: String
    public var dueAt: Date?
    public var points: Double?
    public var url: URL

    enum CodingKeys: String, CodingKey {
        case id, title, courseName, dueAt, points, url
        case courseID = "courseId"
    }
}

public struct Announcement: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var title: String
    public var courseID: Int?
    public var courseName: String
    public var postedAt: Date?
    public var author: String?
    public var snippet: String
    public var url: URL

    enum CodingKeys: String, CodingKey {
        case id, title, courseName, postedAt, author, snippet, url
        case courseID = "courseId"
    }
}

public struct DashboardData: Codable, Sendable, Hashable {
    public var userName: String
    public var baseURL: URL
    public var fetchedAt: Date
    public var courses: [CourseSummary]
    public var courseSelection: CourseSelection
    public var due: [DueItem]
    public var missing: [MissingItem]
    public var announcements: [Announcement]
    /// Parts of the dashboard that failed to load; the rest still shows.
    public var warnings: [String]

    enum CodingKeys: String, CodingKey {
        case userName, fetchedAt, courses, courseSelection, due, missing, announcements, warnings
        case baseURL = "baseUrl"
    }
}
