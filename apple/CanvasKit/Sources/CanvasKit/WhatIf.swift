import Foundation

// What-if grades and "what do I need" (#6). Both run the grade engine itself, so every answer
// follows the same rules as the grade Canvas shows: weights, drop rules and rounding. Nothing
// here talks to Canvas, so the answers are the same in the app and, later, for Claude (#2).

/// A grade to aim for: a percent, or the lowest percent that gets a letter.
public struct GradeTarget: Sendable, Equatable {
    public var percent: Double
    /// The letter, when the target is one.
    public var letter: String?

    public init(percent: Double) {
        self.percent = percent
        letter = nil
    }

    /// The lowest percent that gets this letter in the scheme, compared the way Canvas compares
    /// it. nil when the scheme has no such letter.
    public init?(letter: String, in scheme: GradingScheme) {
        guard let row = scheme.rows.first(where: { $0.name == letter }) else { return nil }
        percent = GradingScheme.threshold(row.minimum)
        self.letter = letter
    }
}

/// What you'd need on some work that isn't graded yet to reach a target grade.
public struct GradeNeed: Sendable, Equatable {
    public enum Outcome: Sendable, Equatable {
        /// Reached even with zeros on all of it. The grade it would be with zeros.
        case guaranteed(atWorst: Double?)
        /// Out of reach even with full marks on all of it. The grade it would be with full marks.
        case impossible(atBest: Double?)
        /// Reached with this percent or more on each, which is these points on each.
        case needs(percent: Double, points: [Int: Double])
    }

    public var target: GradeTarget
    /// The assignments it's for, in the order given.
    public var items: [Int]
    public var outcome: Outcome
    /// Assignments the drop rules leave out at the answer's scores, so they don't change the grade.
    public var dropped: Set<Int>
    /// Assignments in a group whose drop rules could leave them out.
    public var droppable: Set<Int>
    /// Assignments in a group that drops both its lowest and its highest scores. A higher score
    /// there can lower the grade (it may become the highest and be dropped), so for these the
    /// answer is a guide: more may not always be enough, and "out of reach" may not be.
    public var uncertain: Set<Int>
}

/// For several assignments: what you'd need on one, for a score on the others.
public struct GradeTradeoff: Sendable, Equatable, Identifiable {
    /// The same percent on each of the others.
    public var othersPercent: Double
    public var need: GradeNeed

    public var id: Double { othersPercent }
}

extension GradeBook {
    /// The grade book with what-if scores in place of the real ones. A what-if score counts like
    /// a posted grade, even on work that's excused or waiting for review. Scores for assignments
    /// that aren't in the book are ignored.
    public func applying(_ scores: [Int: Double]) -> GradeBook {
        guard !scores.isEmpty else { return self }
        var book = self
        for g in book.groups.indices {
            for a in book.groups[g].assignments.indices {
                guard let score = scores[book.groups[g].assignments[a].id] else { continue }
                book.groups[g].assignments[a].score = score
                book.groups[g].assignments[a].excused = false
                book.groups[g].assignments[a].pendingReview = false
            }
        }
        return book
    }

    /// Work that counts toward the grade, is worth points, and has no grade yet (or one that's
    /// still waiting for review): what "what do I need" works out scores for.
    public var remaining: [Assignment] {
        groups.flatMap(\.assignments).filter { assignment in
            assignment.counts && !assignment.excused && assignment.pointsPossible > 0
                && (assignment.score == nil || assignment.pendingReview)
        }
    }

    public func assignment(_ id: Int) -> Assignment? {
        for group in groups {
            if let assignment = group.assignments.first(where: { $0.id == id }) { return assignment }
        }
        return nil
    }

    /// Whether its group's drop rules could leave this assignment out.
    public func canBeDropped(_ id: Int) -> Bool {
        groups.contains { group in
            (group.dropLowest > 0 || group.dropHighest > 0) && !group.neverDrop.contains(id)
                && group.assignments.contains { $0.id == id }
        }
    }

    /// Whether this assignment's group drops both its lowest and its highest scores, where a
    /// higher score can lower the grade.
    func dropsBothWays(_ id: Int) -> Bool {
        groups.contains { group in
            group.dropLowest > 0 && group.dropHighest > 0 && !group.neverDrop.contains(id)
                && group.assignments.contains { $0.id == id }
        }
    }

    /// Scores to try from an answer, as they'd be typed: each rounded up to a hundredth of a
    /// point, so it still reaches the target, but no higher than full marks.
    public func scoresToTry(_ points: [Int: Double]) -> [Int: Double] {
        points.reduce(into: [:]) { result, entry in
            var exact = Decimal(written: entry.value) * 100
            var hundredths = Decimal()
            NSDecimalRound(&hundredths, &exact, 0, .up)
            let rounded = (hundredths / 100).double
            let full = assignment(entry.key)?.pointsPossible ?? rounded
            result[entry.key] = entry.value <= full ? min(rounded, full) : rounded
        }
    }

    /// The grade, as Canvas shows it, with each of these assignments at a percent of its points.
    public func grade(with items: [Int], at percent: Double) -> CourseGrade {
        applying(scores(items, hundredthsOfPercent: Int((percent * 100).rounded()))).grade(.current)
    }

    /// What you'd need on these assignments to reach the target: the lowest score for one, or
    /// the lowest percent to get on each of several. Answers are to a hundredth of a point for
    /// one assignment and a hundredth of a percent for several, and each is checked with the
    /// grade engine, so Canvas's rounding counts: a total of 84.995% shows as 85%.
    /// Assignments that aren't in the book, don't count or aren't worth points are left out.
    public func need(_ target: GradeTarget, on ids: [Int]) -> GradeNeed {
        var seen: Set<Int> = []
        let items = ids.compactMap(assignment).filter { $0.counts && $0.pointsPossible > 0 && seen.insert($0.id).inserted }
        let itemIDs = items.map(\.id)
        let droppable = Set(itemIDs.filter(canBeDropped))
        let uncertain = Set(itemIDs.filter(dropsBothWays))
        func reaches(_ grade: CourseGrade) -> Bool { (grade.percent ?? -.infinity) >= target.percent }
        func answer(_ outcome: GradeNeed.Outcome, _ grade: CourseGrade) -> GradeNeed {
            GradeNeed(
                target: target,
                items: itemIDs,
                outcome: outcome,
                dropped: grade.dropped.intersection(itemIDs),
                droppable: droppable,
                uncertain: uncertain
            )
        }

        let worst = applying(scores(itemIDs, hundredthsOfPercent: 0)).grade(.current)
        if reaches(worst) { return answer(.guaranteed(atWorst: worst.percent), worst) }
        let best = applying(scores(itemIDs, hundredthsOfPercent: 10_000)).grade(.current)
        if !reaches(best) { return answer(.impossible(atBest: best.percent), best) }

        if let item = items.first, items.count == 1 {
            // Hundredths of a point, ending at full marks exactly (which may not be a whole hundredth).
            let steps = Int((item.pointsPossible * 100).rounded(.up))
            func points(_ step: Int) -> Double { step >= steps ? item.pointsPossible : Double(step) / 100 }
            let step = lowestStep(upTo: steps) { reaches(applying([item.id: points($0)]).grade(.current)) }
            let score = points(step)
            let grade = applying([item.id: score]).grade(.current)
            let percent = (Decimal(written: score) / Decimal(written: item.pointsPossible) * 100).double
            return answer(.needs(percent: percent, points: [item.id: score]), grade)
        }

        let step = lowestStep(upTo: 10_000) { reaches(applying(scores(itemIDs, hundredthsOfPercent: $0)).grade(.current)) }
        let scores = scores(itemIDs, hundredthsOfPercent: step)
        return answer(.needs(percent: Double(step) / 100, points: scores), applying(scores).grade(.current))
    }

    /// For several assignments: what you'd need on `last` for each percent on the others.
    public func tradeoff(_ target: GradeTarget, solvingFor last: Int, others: [Int], at percents: [Double]) -> [GradeTradeoff] {
        let rest = others.filter { $0 != last }
        return percents.map { percent in
            let book = applying(scores(rest, hundredthsOfPercent: Int((percent * 100).rounded())))
            return GradeTradeoff(othersPercent: percent, need: book.need(target, on: [last]))
        }
    }

    /// Each assignment's score at a percent of its points, worked out in decimals so 87.5% of
    /// 40 is exactly 35.
    private func scores(_ ids: [Int], hundredthsOfPercent: Int) -> [Int: Double] {
        var scores: [Int: Double] = [:]
        for id in ids {
            guard let assignment = assignment(id) else { continue }
            let points = Decimal(written: assignment.pointsPossible) * Decimal(hundredthsOfPercent) / 10_000
            scores[id] = points.double
        }
        return scores
    }
}

/// The lowest step from 0 to `top` that `reaches`, given that `top` does and 0 doesn't, and that
/// a higher step never does worse. Grades only go up as scores go up, with one exception: in a
/// group that drops both its lowest and its highest scores, a higher score can lower the grade.
/// Answers for those say so (`GradeNeed.uncertain`).
private func lowestStep(upTo top: Int, _ reaches: (Int) -> Bool) -> Int {
    var low = 0, high = top
    while high - low > 1 {
        let middle = (low + high) / 2
        if reaches(middle) { high = middle } else { low = middle }
    }
    return high
}

extension CourseWork {
    /// Work that's still to be graded, for "what do I need": the grade book's remaining work,
    /// less any that's graded with the grade not posted yet, since that grade is already set.
    public var remaining: [CourseAssignment] {
        let ids = Set(book.remaining.map(\.id))
        return assignments.filter { ids.contains($0.id) && $0.submission?.isGradeHidden != true }
    }
}
