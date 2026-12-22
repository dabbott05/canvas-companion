import Foundation

// What a course's Assignments and Grades pages show: every assignment, in the course's own
// groups, with your submission, and the grade it adds up to. An assignment's own page adds its
// instructions, rubric and comments, which load when you open it.

/// A course's assignments and grades.
public struct CourseWork: Sendable, Equatable {
    /// The course's assignment groups (categories), in Canvas's order.
    public var groups: [AssignmentGroup]
    /// "Weight final grade based on assignment groups". Otherwise every point counts the same.
    public var weighted: Bool
    /// The letter scale, when the course uses one the app understands.
    public var scheme: GradingScheme?
    /// The total Canvas shows you, and its letter. nil while nothing's graded, or when the
    /// instructor hides totals.
    public var canvasPercent: Double?
    public var canvasLetter: String?
    /// The instructor turned off totals for students. Each group's total still shows, as in Canvas.
    public var totalHidden: Bool
    /// The course splits its grade into grading periods. The totals here are for the whole course.
    public var hasGradingPeriods: Bool
    /// The grade engine's working: each group's total, and what the drop rules left out.
    public var grade: CourseGrade
    /// What the grade engine works from, for what-if grades and "what do I need".
    public var book: GradeBook

    /// Every assignment, group by group.
    public var assignments: [CourseAssignment] { groups.flatMap(\.assignments) }

    /// The engine's total for one group.
    public func total(for groupID: Int) -> CourseGrade.Group? {
        grade.groups.first { $0.id == groupID }
    }
}

/// An assignment group: "Exams", "Homework". Its weight only counts when the course is weighted.
public struct AssignmentGroup: Sendable, Hashable, Identifiable {
    public var id: Int
    public var name: String
    /// Percent of the course grade.
    public var weight: Double
    public var dropLowest: Int
    public var dropHighest: Int
    public var assignments: [CourseAssignment]
}

/// How an assignment is graded, which decides how its grade reads.
public enum GradingType: String, Sendable, Hashable {
    case points
    case percent
    case passFail = "pass_fail"
    case letterGrade = "letter_grade"
    case gpaScale = "gpa_scale"
    case notGraded = "not_graded"
}

/// How the class did on an assignment.
public struct ScoreStatistics: Sendable, Hashable {
    public var low: Double
    public var high: Double
    public var mean: Double
    public var median: Double?
    public var lowerQuartile: Double?
    public var upperQuartile: Double?
}

/// Your submission for an assignment.
public struct AssignmentSubmission: Sendable, Hashable {
    public enum State: Sendable, Hashable {
        case unsubmitted, submitted, pendingReview, graded
    }

    public var state: State
    /// nil until it's graded, and while the grade isn't posted.
    public var score: Double?
    /// As Canvas shows it: "86", "92%", "A-", "complete".
    public var grade: String?
    public var excused: Bool
    public var late: Bool
    public var missing: Bool
    public var submittedAt: Date?
    public var postedAt: Date?
    /// Points the late policy took off. The score already has them taken off.
    public var pointsDeducted: Double?
    public var attempt: Int?

    /// Graded, but the instructor hasn't posted the grade for you to see. Canvas leaves the
    /// score out, so it mustn't read as no grade, or as zero.
    public var isGradeHidden: Bool {
        state == .graded && score == nil && grade == nil && postedAt == nil && !excused
    }
}

public struct CourseAssignment: Sendable, Hashable, Identifiable {
    public var id: Int
    public var name: String
    public var groupID: Int
    /// Assignment, quiz or discussion.
    public var kind: ItemKind
    public var dueAt: Date?
    /// When it opens and closes for submissions, if the instructor set dates.
    public var unlockAt: Date?
    public var lockAt: Date?
    public var pointsPossible: Double?
    public var gradingType: GradingType
    /// Canvas's names: "online_upload", "online_text_entry", "on_paper", "none"…
    public var submissionTypes: [String]
    /// How many times you can submit. nil (or -1 from Canvas) for no limit.
    public var allowedAttempts: Int?
    public var url: URL
    /// Counts toward the course grade.
    public var counts: Bool
    public var submission: AssignmentSubmission?
    /// Only when the instructor shows them and your own grade is posted.
    public var statistics: ScoreStatistics?
}

/// What to show next to an assignment.
public enum AssignmentStatus: Sendable, Hashable {
    case excused
    /// Has a grade you can see.
    case graded
    /// Graded, but not posted for you yet.
    case gradeHidden
    /// Part of it (like a quiz's essay questions) still needs grading.
    case pendingReview
    /// Handed in, not graded yet.
    case submitted
    /// Canvas marks it missing.
    case missing
    /// Past its due date and not handed in, but not marked missing.
    case pastDue
    /// Still to do.
    case open
    /// Nothing to hand in through Canvas: on paper, or no submission.
    case nothingToSubmit
}

extension CourseAssignment {
    /// You hand it in through Canvas (or a tool in Canvas), not on paper or not at all.
    public var takesSubmissions: Bool {
        submissionTypes.contains { !Self.offlineTypes.contains($0) }
    }

    private static let offlineTypes: Set<String> = ["none", "on_paper", "not_graded", "wiki_page"]

    /// What happened to it, which wins over timing: a graded assignment is graded even if late.
    /// Late and missing still show next to a grade (see `submission`).
    public func status(now: Date) -> AssignmentStatus {
        let submission = submission
        if submission?.excused == true { return .excused }
        if submission?.state == .pendingReview { return .pendingReview }
        if submission?.score != nil || submission?.grade != nil { return .graded }
        if submission?.isGradeHidden == true { return .gradeHidden }
        if submission?.state == .submitted || submission?.submittedAt != nil { return .submitted }
        if submission?.missing == true { return .missing }
        guard takesSubmissions else { return .nothingToSubmit }
        if let dueAt, dueAt < now { return .pastDue }
        return .open
    }
}

// MARK: - By date

/// Canvas's "Show by date" sections on the Assignments page.
public enum DateSection: Sendable, Hashable, CaseIterable {
    /// Still to hand in, and past its due date.
    case overdue
    /// Due from now on, soonest first.
    case upcoming
    case undated
    /// Due before now, most recent first.
    case past
}

public struct DatedAssignments: Sendable, Hashable, Identifiable {
    public var section: DateSection
    public var assignments: [CourseAssignment]
    public var id: DateSection { section }
}

extension CourseWork {
    /// The assignments in Canvas's "by date" sections, leaving out empty ones.
    public func byDate(now: Date) -> [DatedAssignments] {
        var sections: [DateSection: [CourseAssignment]] = [:]
        for assignment in assignments {
            let section: DateSection
            switch assignment.status(now: now) {
            case .missing, .pastDue: section = .overdue
            default:
                if let due = assignment.dueAt {
                    section = due >= now ? .upcoming : .past
                } else {
                    section = .undated
                }
            }
            sections[section, default: []].append(assignment)
        }
        // Swift's sort is stable, so ties (and undated work) keep the course's own order.
        let distantFuture = Date.distantFuture
        sections[.overdue]?.sort { ($0.dueAt ?? distantFuture) < ($1.dueAt ?? distantFuture) }
        sections[.upcoming]?.sort { $0.dueAt! < $1.dueAt! }
        sections[.past]?.sort { $0.dueAt! > $1.dueAt! }
        return DateSection.allCases.compactMap { section in
            sections[section].map { DatedAssignments(section: section, assignments: $0) }
        }
    }
}

// MARK: - From Canvas

extension CanvasClient {
    /// The course's assignment groups, assignments, your submissions and the class statistics,
    /// plus the course's grade settings and the total Canvas shows you.
    public func courseWork(courseID: Int) async throws(CanvasError) -> CourseWork {
        do {
            async let course: RawCourse = get(
                "/api/v1/courses/\(courseID)",
                query: repeated("include[]", ["total_scores", "grading_scheme", "current_grading_period_scores"])
            )
            async let groups: [RawGroup] = getAll(
                "/api/v1/courses/\(courseID)/assignment_groups",
                query: repeated("include[]", ["assignments", "submission", "score_statistics"])
                    // Each assignment's own page loads these.
                    + repeated("exclude_response_fields[]", ["description", "rubric"])
            )
            return CourseWork(course: try await course, groups: try await groups, baseURL: baseURL)
        } catch let error as CanvasError {
            throw error
        } catch {
            throw .cancelled
        }
    }
}

extension CourseWork {
    init(course: RawCourse, groups raw: [RawGroup], baseURL: URL) {
        let weighted = course.applyAssignmentGroupWeights == true
        let book = GradeBook(weightedGroups: weighted, groups: raw)
        let ordered = raw.sorted { ($0.position ?? .max, $0.id) < ($1.position ?? .max, $1.id) }
        groups = ordered.map { group in
            AssignmentGroup(
                id: group.id,
                name: group.name,
                weight: group.groupWeight ?? 0,
                dropLowest: group.rules?.dropLowest ?? 0,
                dropHighest: group.rules?.dropHighest ?? 0,
                assignments: (group.assignments ?? [])
                    .sorted { ($0.position ?? .max, $0.id) < ($1.position ?? .max, $1.id) }
                    .map { CourseAssignment($0, groupID: group.id, courseID: course.id, baseURL: baseURL) }
            )
        }
        self.weighted = weighted
        // Canvas sends its default scheme even for courses without one, and points-based
        // schemes aren't handled yet. The same rule as the grade check.
        let usesScheme = course.pointsBasedGradingScheme != true && course.gradingStandardId != nil
        scheme = usesScheme ? course.gradingScheme?.value.map(GradingScheme.init(canvas:)) : nil
        let enrollment = course.enrollments?.first { $0.type == "student" } ?? course.enrollments?.first
        totalHidden = course.hideFinalGrades == true
        canvasPercent = totalHidden ? nil : enrollment?.computedCurrentScore
        canvasLetter = totalHidden ? nil : enrollment?.computedCurrentGrade
        hasGradingPeriods = course.hasGradingPeriods == true
        grade = book.grade(.current)
        self.book = book
    }
}

extension CourseAssignment {
    init(_ raw: RawAssignment, groupID: Int, courseID: Int, baseURL: URL) {
        let types = raw.submissionTypes ?? []
        id = raw.id
        name = raw.name ?? "Untitled assignment"
        self.groupID = groupID
        kind = types.contains("online_quiz") ? .quiz : types.contains("discussion_topic") ? .discussion : .assignment
        dueAt = parseCanvasDate(raw.dueAt)
        unlockAt = parseCanvasDate(raw.unlockAt)
        lockAt = parseCanvasDate(raw.lockAt)
        pointsPossible = raw.pointsPossible
        gradingType = raw.gradingType.flatMap(GradingType.init(rawValue:)) ?? .points
        submissionTypes = types
        allowedAttempts = raw.allowedAttempts.flatMap { $0 > 0 ? $0 : nil }
        url = canvasLink(raw.htmlUrl, on: baseURL)
            ?? baseURL.appending(path: "courses/\(courseID)/assignments/\(raw.id)")
        counts = GradeBook.Assignment.counts(raw)
        submission = raw.submission?.value.map(AssignmentSubmission.init)
        statistics = raw.scoreStatistics.flatMap(ScoreStatistics.init)
    }
}

extension AssignmentSubmission {
    init(_ raw: RawAssignment.Submission) {
        state = switch raw.workflowState {
        case "graded": .graded
        case "pending_review": .pendingReview
        case "submitted": .submitted
        default: .unsubmitted
        }
        score = raw.score
        grade = raw.grade
        excused = raw.excused == true
        late = raw.late == true
        missing = raw.missing == true
        submittedAt = parseCanvasDate(raw.submittedAt)
        postedAt = parseCanvasDate(raw.postedAt)
        pointsDeducted = raw.pointsDeducted.flatMap { $0 > 0 ? $0 : nil }
        attempt = raw.attempt
    }
}

extension ScoreStatistics {
    init?(_ raw: RawAssignment.Statistics) {
        guard let low = raw.min, let high = raw.max, let mean = raw.mean else { return nil }
        self.init(low: low, high: high, mean: mean, median: raw.median, lowerQuartile: raw.lowerQ, upperQuartile: raw.upperQ)
    }
}

// MARK: - One assignment's page

/// What an assignment's own page adds: the instructions, the rubric with your marks, and comments.
public struct AssignmentDetails: Sendable, Equatable {
    public var assignment: CourseAssignment
    /// The instructions as plain paragraphs. Formatting, links and images stay in Canvas until
    /// the app can show Canvas's HTML safely (#36).
    public var description: [String]
    public var rubric: Rubric?
    /// Comments on your submission, oldest first. Canvas leaves out ones not posted yet.
    public var comments: [SubmissionComment]
}

public struct Rubric: Sendable, Equatable {
    public var title: String?
    public var criteria: [Criterion]
    public var pointsPossible: Double?
    /// The instructor hides the points, showing only the ratings.
    public var hidePoints: Bool
    public var hideScoreTotal: Bool

    /// Your rubric points, when the instructor has marked it. Rows left out of the score don't count.
    public var score: Double? {
        let marked = criteria.filter { $0.countsTowardScore }.compactMap { $0.assessment?.points }
        return marked.isEmpty ? nil : marked.reduce(0, +)
    }

    public struct Criterion: Sendable, Equatable, Identifiable {
        public var id: String
        public var description: String
        public var longDescription: String?
        public var points: Double?
        public var countsTowardScore: Bool
        public var ratings: [Rating]
        /// Your mark for this row, once the grade is posted.
        public var assessment: Assessment?
    }

    public struct Rating: Sendable, Equatable, Identifiable {
        public var id: String
        public var description: String
        public var longDescription: String?
        public var points: Double?
    }

    public struct Assessment: Sendable, Equatable {
        public var points: Double?
        public var ratingID: String?
        public var comments: String?
    }
}

public struct SubmissionComment: Sendable, Equatable, Identifiable {
    public var id: Int
    public var author: String?
    public var postedAt: Date?
    public var text: String
}

extension CanvasClient {
    /// One assignment with its instructions, rubric, your rubric marks and the comments on
    /// your submission.
    public func assignmentDetails(courseID: Int, assignmentID: Int) async throws(CanvasError) -> AssignmentDetails {
        let path = "/api/v1/courses/\(courseID)/assignments/\(assignmentID)"
        do {
            async let assignment: RawAssignment = get(path, query: repeated("include[]", ["submission", "score_statistics"]))
            async let submission = submissionDetail(path + "/submissions/self")
            return AssignmentDetails(
                raw: try await assignment,
                submission: try await submission,
                courseID: courseID,
                baseURL: baseURL
            )
        } catch let error as CanvasError {
            throw error
        } catch {
            throw .cancelled
        }
    }

    /// Your rubric marks and comments. Nil when Canvas has no submission to show, which
    /// shouldn't keep the rest of the assignment from showing.
    private func submissionDetail(_ path: String) async throws(CanvasError) -> RawSubmissionDetail? {
        do {
            return try await get(path, query: repeated("include[]", ["rubric_assessment", "submission_comments"]))
        } catch where error.isRefused {
            return nil
        }
    }
}

extension AssignmentDetails {
    init(raw: RawAssignment, submission: RawSubmissionDetail?, courseID: Int, baseURL: URL) {
        assignment = CourseAssignment(raw, groupID: raw.assignmentGroupId ?? 0, courseID: courseID, baseURL: baseURL)
        description = htmlParagraphs(raw.description)
        rubric = raw.rubric.map { Rubric(criteria: $0, settings: raw.rubricSettings, marks: submission?.rubricAssessment) }
        comments = (submission?.submissionComments ?? []).compactMap(\.value).compactMap { comment in
            let text = (comment.comment ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return SubmissionComment(
                id: comment.id,
                author: comment.author?.displayName ?? comment.authorName,
                postedAt: parseCanvasDate(comment.createdAt),
                text: text
            )
        }
    }
}

extension Rubric {
    init(criteria raw: [RawCriterion], settings: RawRubricSettings?, marks: [String: Lenient<RawSubmissionDetail.Assessment>]?) {
        title = settings?.title
        pointsPossible = settings?.pointsPossible
        hidePoints = settings?.hidePoints == true
        hideScoreTotal = settings?.hideScoreTotal == true
        criteria = raw.map { row in
            let id = row.id.description
            let mark = marks?[id]?.value
            return Criterion(
                id: id,
                description: row.description ?? "",
                longDescription: row.longDescription.flatMap { $0.isEmpty ? nil : $0 },
                points: row.points,
                countsTowardScore: row.ignoreForScoring != true,
                ratings: (row.ratings ?? []).enumerated().map { index, rating in
                    Rating(
                        id: rating.id?.description ?? "\(id)-\(index)",
                        description: rating.description ?? "",
                        longDescription: rating.longDescription.flatMap { $0.isEmpty ? nil : $0 },
                        points: rating.points
                    )
                },
                assessment: mark.map {
                    Assessment(
                        points: $0.points,
                        ratingID: $0.ratingId?.description,
                        comments: $0.comments.flatMap { $0.isEmpty ? nil : $0 }
                    )
                }
            )
        }
    }
}
