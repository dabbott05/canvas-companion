import Foundation

// Works out a course grade from its assignments and your scores, the way Canvas does, so that
// what-if grades and "what do I need" answers (#6) start from the same number Canvas shows.
//
// The reference for the rules was Canvas's own calculator: lib/grade_calculator.rb, which gives
// the course totals the dashboard shows, and the matching code in Canvas's web app. This is our
// own code, not a copy of either. Where the two differ, this follows the server.

/// A course's assignment groups (categories), assignments and your scores.
public struct GradeBook: Sendable, Equatable {
    /// True when the course weights its assignment groups ("Weight final grade based on
    /// assignment groups"). Otherwise every point counts the same.
    public var weightedGroups: Bool
    public var groups: [Group]

    public init(weightedGroups: Bool, groups: [Group]) {
        self.weightedGroups = weightedGroups
        self.groups = groups
    }

    public struct Group: Sendable, Equatable, Identifiable {
        public var id: Int
        public var name: String
        /// Percent of the course grade. Only used when the groups are weighted.
        public var weight: Double
        public var dropLowest: Int
        public var dropHighest: Int
        /// Assignments the drop rules never drop.
        public var neverDrop: Set<Int>
        public var assignments: [Assignment]

        public init(
            id: Int,
            name: String,
            weight: Double = 0,
            dropLowest: Int = 0,
            dropHighest: Int = 0,
            neverDrop: Set<Int> = [],
            assignments: [Assignment]
        ) {
            self.id = id
            self.name = name
            self.weight = weight
            self.dropLowest = dropLowest
            self.dropHighest = dropHighest
            self.neverDrop = neverDrop
            self.assignments = assignments
        }
    }

    public struct Assignment: Sendable, Equatable, Identifiable {
        public var id: Int
        public var name: String
        /// 0 when Canvas has none.
        public var pointsPossible: Double
        /// Your score. nil while it isn't graded, or while the grade isn't posted for you to see.
        public var score: Double?
        public var excused: Bool
        /// Has a score that's still waiting for review. It's left out of the current grade.
        public var pendingReview: Bool
        /// False for work Canvas never counts in the grade: unpublished, a "Not graded"
        /// submission type, or "Do not count this assignment towards the final grade".
        public var counts: Bool

        public init(
            id: Int,
            name: String = "",
            pointsPossible: Double,
            score: Double?,
            excused: Bool = false,
            pendingReview: Bool = false,
            counts: Bool = true
        ) {
            self.id = id
            self.name = name
            self.pointsPossible = pointsPossible
            self.score = score
            self.excused = excused
            self.pendingReview = pendingReview
            self.counts = counts
        }
    }
}

/// Which work a grade counts.
public enum GradeScope: Sendable {
    /// Graded work only. This is the grade Canvas shows.
    case current
    /// Everything, with work that isn't graded yet counted as zero.
    case final
}

/// A course grade, and how each assignment group adds up.
public struct CourseGrade: Sendable, Equatable {
    /// Percent, rounded to 2 places like Canvas. nil while nothing counts yet.
    public var percent: Double?
    public var groups: [Group]

    /// Every assignment the drop rules left out.
    public var dropped: Set<Int> { groups.reduce(into: []) { $0.formUnion($1.dropped) } }

    public struct Group: Sendable, Equatable, Identifiable {
        public var id: Int
        /// Points earned and possible, after drops.
        public var score: Double
        public var possible: Double
        /// Percent, rounded to 2 places. nil when nothing in the group is worth points.
        public var percent: Double?
        /// Assignments the drop rules left out.
        public var dropped: Set<Int>
    }
}

extension GradeBook {
    /// Works out the grade the way Canvas does.
    public func grade(_ scope: GradeScope = .current) -> CourseGrade {
        let sums = groups.map { $0.sum(scope) }
        let results = sums.map { sum in
            CourseGrade.Group(
                id: sum.id,
                score: sum.score.double,
                possible: sum.possible.double,
                percent: Self.percent(sum.score, of: sum.possible),
                dropped: sum.dropped
            )
        }
        let percent = weightedGroups ? Self.weightedPercent(sums) : Self.pointsPercent(sums)
        return CourseGrade(percent: percent, groups: results)
    }

    /// Each group's percent times its weight, added up. Groups with nothing worth points yet
    /// are left out, and when the weights left don't add up to 100 the total is scaled up to
    /// match. A total over 100 (extra credit) isn't scaled down.
    private static func weightedPercent(_ sums: [GroupSum]) -> Double? {
        let counted = sums.filter { $0.possible != 0 }
        let fullWeight = counted.reduce(Decimal(0)) { $0 + $1.weight }
        guard fullWeight != 0 else { return nil }
        var total = counted.reduce(Decimal(0)) { $0 + $1.score / $1.possible * $1.weight }
        if fullWeight < 100 {
            total = total / fullWeight * 100
        }
        return canvasRounded(total.double)
    }

    /// Points earned over points possible, across every group.
    private static func pointsPercent(_ sums: [GroupSum]) -> Double? {
        percent(sums.reduce(Decimal(0)) { $0 + $1.score }, of: sums.reduce(Decimal(0)) { $0 + $1.possible })
    }

    /// A score as a percent of the points possible, in decimals, rounded half up to 2 places:
    /// 17.999 out of 20 is 89.995%, which rounds to 90. Canvas's server turns the score into a
    /// floating-point number on the way, which can only matter past about 15 digits.
    private static func percent(_ score: Decimal, of possible: Decimal) -> Double? {
        guard possible > 0 else { return nil }
        return (Decimal(written: score.double) / possible * 100).rounded(places: 2).double
    }
}

/// A group's points after drops, in decimals, so 0.1 + 0.2 is exactly 0.3 as it is in Canvas.
private struct GroupSum {
    let id: Int
    let weight: Decimal
    let score: Decimal
    let possible: Decimal
    let dropped: Set<Int>
}

extension GradeBook.Group {
    fileprivate func sum(_ scope: GradeScope) -> GroupSum {
        let scored: [ScoredWork] = assignments.compactMap { assignment in
            guard assignment.counts, !assignment.excused else { return nil }
            let points = finiteOrZero(assignment.pointsPossible)
            switch scope {
            case .current:
                guard let score = assignment.score, !assignment.pendingReview else { return nil }
                return ScoredWork(id: assignment.id, score: finiteOrZero(score), possible: points)
            case .final:
                return ScoredWork(id: assignment.id, score: finiteOrZero(assignment.score ?? 0), possible: points)
            }
        }
        let kept = keptAfterDrops(scored, dropLowest: dropLowest, dropHighest: dropHighest, neverDrop: neverDrop)
        let keptIDs = Set(kept.map(\.id))
        return GroupSum(
            id: id,
            weight: Decimal(written: finiteOrZero(weight)),
            score: kept.reduce(Decimal(0)) { $0 + Decimal(written: $1.score) },
            possible: kept.reduce(Decimal(0)) { $0 + Decimal(written: $1.possible) },
            dropped: Set(scored.map(\.id)).subtracting(keptIDs)
        )
    }
}

/// Canvas counts a score or points value it can't read as 0.
private func finiteOrZero(_ value: Double) -> Double {
    value.isFinite ? value : 0
}

/// Rounds to 2 places the way Canvas's server rounds a weighted total (Ruby's `Float#round`):
/// half up, on the number as it's written. So 89.995 rounds to 90, but 89.99499999999999
/// rounds to 89.99.
func canvasRounded(_ value: Double, places: Int = 2) -> Double {
    guard value.isFinite else { return value }
    return Decimal(written: value).rounded(places: places).double
}

extension Decimal {
    /// The number as Swift writes it, the shortest form that reads back the same: 0.1 is
    /// exactly 0.1, the way Ruby and JavaScript turn numbers into decimals.
    init(written value: Double) {
        self = Decimal(string: "\(value)", locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(value)
    }

    /// Rounded half up (away from zero) to this many decimal places.
    func rounded(places: Int) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, places, .plain)
        return result
    }

    /// The nearest Double. Goes through text, which rounds correctly.
    var double: Double {
        Double(description) ?? NSDecimalNumber(decimal: self).doubleValue
    }
}
