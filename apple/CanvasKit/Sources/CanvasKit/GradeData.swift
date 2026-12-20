import Foundation

// Loads what the grade engine needs from Canvas: a course's assignment groups, their
// assignments, and your submissions.

extension CanvasClient {
    /// A course's assignment groups, assignments and your scores, ready for the grade engine.
    /// `weightedGroups` is the course's "Weight final grade based on assignment groups"
    /// setting (`apply_assignment_group_weights`).
    public func gradeBook(courseID: Int, weightedGroups: Bool) async throws(CanvasError) -> GradeBook {
        let groups: [RawGroup] = try await getAll(
            "/api/v1/courses/\(courseID)/assignment_groups",
            query: repeated("include[]", ["assignments", "submission"])
                // Descriptions and rubrics can be long, and the engine doesn't use them.
                + repeated("exclude_response_fields[]", ["description", "rubric"])
        )
        return GradeBook(weightedGroups: weightedGroups, groups: groups)
    }
}

extension GradeBook {
    init(weightedGroups: Bool, groups: [RawGroup]) {
        let ordered = groups.sorted { ($0.position ?? .max, $0.id) < ($1.position ?? .max, $1.id) }
        self.init(weightedGroups: weightedGroups, groups: ordered.map(Group.init))
    }
}

extension GradeBook.Group {
    init(_ raw: RawGroup) {
        self.init(
            id: raw.id,
            name: raw.name,
            weight: raw.groupWeight ?? 0,
            dropLowest: raw.rules?.dropLowest ?? 0,
            dropHighest: raw.rules?.dropHighest ?? 0,
            neverDrop: Set((raw.rules?.neverDrop ?? []).compactMap { Int($0.description) }),
            assignments: (raw.assignments ?? []).map(GradeBook.Assignment.init)
        )
    }
}

extension GradeBook.Assignment {
    init(_ raw: RawAssignment) {
        let submission = raw.submission?.value
        self.init(
            id: raw.id,
            name: raw.name ?? "",
            pointsPossible: raw.pointsPossible ?? 0,
            score: submission?.score,
            excused: submission?.excused ?? false,
            pendingReview: submission?.workflowState == "pending_review",
            counts: Self.counts(raw)
        )
    }

    /// Whether Canvas counts an assignment in the grade at all. It leaves out unpublished
    /// work (students don't normally see it anyway), work marked "Do not count this
    /// assignment towards the final grade", and work whose only submission type is "Not
    /// graded" or a page (the kind used for mastery paths).
    static func counts(_ raw: RawAssignment) -> Bool {
        let types = raw.submissionTypes ?? []
        return raw.published != false
            && raw.omitFromFinalGrade != true
            && types != ["not_graded"]
            && types != ["wiki_page"]
    }
}

extension GradingScheme {
    init(canvas rows: [RawSchemeRow]) {
        self.init(rows.map { Row($0.name, from: $0.value) })
    }
}
