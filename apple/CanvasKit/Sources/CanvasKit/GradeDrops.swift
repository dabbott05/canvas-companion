import Foundation

// An assignment group's "drop lowest" and "drop highest" rules.
//
// Canvas doesn't simply drop the lowest percentages. It looks for the assignments whose removal
// leaves the best grade for the group (and, for "drop highest", the worst), which differs when
// assignments are worth different points. With 9/10, 0/1 and 50/100, dropping one keeps 9/10
// and 0/1 (82%), not 9/10 and 50/100 (54%), even though 0/1 is the lowest percentage.
//
// Canvas finds that choice with the method from "Dropping Lowest Grades" by Daniel and Jonathan
// Kane: guess a grade, check whether some choice of assignments beats it, and halve the range
// the grade can be in until it's small enough. The search below is our own code for that
// method, with the same starting range and stopping point as Canvas's server. Those decide what
// Canvas keeps in groups where the search doesn't land on the best choice, which happens with
// 0-point work, with scores well over the points possible, and when two choices tie. Showing the
// grade Canvas shows matters more here than finding a better choice than Canvas does.

/// An assignment that counts in a group grade, with its score for the grade being worked out.
struct ScoredWork: Equatable {
    let id: Int
    let score: Double
    let possible: Double
}

/// The assignments a group keeps after its drop rules. Assignments in `neverDrop` are always
/// kept, and count when choosing which others to drop.
func keptAfterDrops(_ work: [ScoredWork], dropLowest: Int, dropHighest: Int, neverDrop: Set<Int>) -> [ScoredWork] {
    guard dropLowest > 0 || dropHighest > 0 else { return work }

    let fixed = work.filter { neverDrop.contains($0.id) }
    let droppable = work.filter { !neverDrop.contains($0.id) }.sorted { $0.id < $1.id }
    guard !droppable.isEmpty else { return fixed }

    // Always keep at least one, and skip "drop highest" when the two rules together would
    // drop everything.
    let lowest = min(dropLowest, droppable.count - 1)
    let highest = lowest + dropHighest >= droppable.count ? 0 : dropHighest
    let keepAfterLowest = droppable.count - lowest
    let keepAfterHighest = keepAfterLowest - highest

    let kept: [ScoredWork]
    if (fixed + droppable).contains(where: { $0.possible > 0 }) {
        let search = DropSearch(fixed: fixed, largestPossible: (fixed + droppable).map(\.possible).max() ?? 0)
        let afterLowest = search.keep(keepAfterLowest, of: droppable, best: true)
        kept = search.keep(keepAfterHighest, of: afterLowest, best: false)
    } else {
        // Nothing is worth points (extra credit only), so there's no percentage: go by score.
        // Ties keep the earlier assignment first.
        let byScore = droppable.sorted { ($0.score, $0.id) < ($1.score, $1.id) }
        kept = Array(byScore.suffix(keepAfterLowest).prefix(keepAfterHighest))
    }
    return kept + fixed
}

/// Canvas's search for which assignments to keep, alongside the work that's never dropped.
///
/// It works in decimals, as Canvas's server does, so that two assignments with the same
/// percentage (8/10 and 16/20) tie exactly, and the tie goes the same way. One case can still
/// differ: when the search lands exactly on a percentage that's an endless decimal, like
/// 18/17.5, the result depends on how Canvas's decimal library rounds it, and that changes
/// between versions. It takes 0-point work and a score over full marks in the same group.
private struct DropSearch {
    /// The work that's never dropped. It counts toward every choice's grade.
    let fixed: [ScoredWork]
    /// The most points any one assignment in the group is worth. It sets how precise the
    /// search gets.
    let largestPossible: Double

    /// The `count` assignments from `candidates` that, with the fixed work, give the best
    /// grade (or the worst, when `best` is false), as Canvas's search finds them.
    func keep(_ count: Int, of candidates: [ScoredWork], best: Bool) -> [ScoredWork] {
        guard candidates.count > count else { return candidates }

        let all = candidates + fixed
        let worthPoints = all.filter { $0.possible != 0 }
        let extraCredit = all.filter { $0.possible == 0 }
        guard !worthPoints.isEmpty else {
            // Looking for the worst, after looking for the best kept only 0-point work, and the
            // fixed work is 0-point too. Canvas keeps the highest scores here, choosing from
            // the fixed work as well. Fixed work it keeps then counts twice, and this matches
            // that.
            let ordered = all.enumerated().sorted { ($0.element.score, $0.offset) < ($1.element.score, $1.offset) }
            return ordered.suffix(count).map(\.element)
        }

        // The grade of the choice being looked for is somewhere in this range.
        let grades = worthPoints.map { decimal($0.score) / decimal($0.possible) }.sorted()
        var low = grades[0]
        var high = extraCredit.isEmpty ? grades[grades.count - 1] : estimatedTop(worthPoints, extraCredit)
        let precision = 1 / (2 * Decimal(count) * decimal(largestPossible) * decimal(largestPossible))

        var guess = (low + high) / 2
        var (lead, chosen) = choice(count, of: candidates, against: guess, best: best)
        while high - low >= precision {
            // If the chosen work comes out at or above the guess, the grade being looked for is
            // at least the guess. Otherwise it's below.
            if lead < 0 { high = guess } else { low = guess }
            guess = (low + high) / 2
            if guess == low || guess == high { break }
            (lead, chosen) = choice(count, of: candidates, against: guess, best: best)
        }
        return chosen
    }

    /// The `count` candidates that score furthest above a guessed grade (or furthest below it,
    /// when `best` is false), in that order, and how many points the choice, with the fixed
    /// work, comes out ahead of the guess.
    ///
    /// Ties keep the candidates' order, as Canvas does. That's assignment order when dropping
    /// the lowest. When dropping the highest, it's the order the first step ranked them in.
    private func choice(_ count: Int, of candidates: [ScoredWork], against guess: Decimal, best: Bool) -> (lead: Decimal, chosen: [ScoredWork]) {
        func margin(_ work: ScoredWork) -> Decimal { decimal(work.score) - guess * decimal(work.possible) }
        let ranked = candidates.enumerated().map { (order: $0.offset, work: $0.element, margin: margin($0.element)) }.sorted { a, b in
            if a.margin != b.margin { return best ? a.margin > b.margin : a.margin < b.margin }
            return a.order < b.order
        }.prefix(count)
        let lead = ranked.reduce(Decimal(0)) { $0 + $1.margin } + fixed.reduce(Decimal(0)) { $0 + margin($1) }
        return (lead, ranked.map(\.work))
    }

    /// With 0-point work the best grade can be above any single assignment's, so Canvas starts
    /// from an estimate: full marks on the work worth points (or the actual points, if more),
    /// plus every 0-point score, over the points possible. Scores are added in floating point,
    /// as Canvas does. The estimate can be too low when a few assignments are well over full
    /// marks, and then Canvas, and this, settle for a choice that isn't the best.
    private func estimatedTop(_ worthPoints: [ScoredWork], _ extraCredit: [ScoredWork]) -> Decimal {
        let possible = worthPoints.reduce(Decimal(0)) { $0 + decimal($1.possible) }
        let earned = worthPoints.reduce(0.0) { $0 + $1.score }
        let extra = extraCredit.reduce(0.0) { $0 + $1.score }
        let top = decimal(earned) > possible ? earned + extra : (possible + decimal(extra)).double
        return decimal(top) / possible
    }
}

private func decimal(_ value: Double) -> Decimal {
    Decimal(written: value)
}
