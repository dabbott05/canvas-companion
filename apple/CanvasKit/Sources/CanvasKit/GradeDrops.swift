import Foundation

// An assignment group's "drop lowest" and "drop highest" rules.
//
// Canvas doesn't simply drop the lowest percentages. It drops whichever assignments leave you
// the best grade for the group (and, for "drop highest", the worst), which differs when
// assignments are worth different points. With 9/10, 0/1 and 50/100, dropping one keeps 9/10
// and 0/1 (82%), not 9/10 and 50/100 (54%), even though 0/1 is the lowest percentage. Canvas
// follows "Dropping Lowest Grades" by Daniel and Jonathan Kane for this. The search below is
// our own, and finds the same best choice exactly.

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
    let droppable = work.filter { !neverDrop.contains($0.id) }
    guard !droppable.isEmpty else { return fixed }

    // Always keep at least one, and skip "drop highest" when the two rules together would
    // drop everything.
    let lowest = min(dropLowest, droppable.count - 1)
    let highest = lowest + dropHighest >= droppable.count ? 0 : dropHighest
    let keepAfterLowest = droppable.count - lowest
    let keepAfterHighest = keepAfterLowest - highest

    let kept: [ScoredWork]
    if (fixed + droppable).contains(where: { $0.possible > 0 }) {
        let afterLowest = choose(keepAfterLowest, of: droppable, alongside: fixed, best: true)
        kept = choose(keepAfterHighest, of: afterLowest, alongside: fixed, best: false)
    } else {
        // Nothing is worth points (extra credit only), so there's no percentage: go by score.
        let byScore = droppable.sorted { ($0.score, $0.id) < ($1.score, $1.id) }
        kept = Array(byScore.suffix(keepAfterLowest).prefix(keepAfterHighest))
    }
    return kept + fixed
}

/// The `count` assignments from `candidates` that, together with `fixed`, give the best grade
/// (or the worst, when `best` is false).
///
/// It guesses a grade, keeps the assignments that beat that guess by the most points (or miss
/// it by the most), and uses the grade those give as the next guess. Each round's grade is at
/// least as good as the last, and there are only so many ways to choose, so it settles, and
/// where it settles is the best grade any choice can give (Dinkelbach's method).
private func choose(_ count: Int, of candidates: [ScoredWork], alongside fixed: [ScoredWork], best: Bool) -> [ScoredWork] {
    guard candidates.count > count else { return candidates }

    func grade(_ chosen: [ScoredWork]) -> Double {
        let score = (chosen + fixed).reduce(0) { $0 + $1.score }
        let possible = (chosen + fixed).reduce(0) { $0 + $1.possible }
        if possible > 0 { return score / possible }
        // Only extra credit: as good as it gets.
        return score > 0 ? .infinity : 0
    }

    /// The `count` assignments that do best (or worst) against a guessed grade. Ties keep the
    /// earlier assignment, as in Canvas.
    func pick(against guess: Double) -> [ScoredWork] {
        let ranked = candidates.sorted { a, b in
            let (x, y) = (margin(a, guess), margin(b, guess))
            if x != y { return best ? x > y : x < y }
            return a.id < b.id
        }
        return Array(ranked.prefix(count))
    }

    /// How far an assignment's score is above the guessed grade, in points.
    func margin(_ work: ScoredWork, _ guess: Double) -> Double {
        work.possible == 0 ? work.score : work.score - guess * work.possible
    }

    var chosen = pick(against: 0)
    var current = grade(chosen)
    if !current.isFinite {
        // Kept nothing worth points, only extra credit. That's as good as a grade gets: keep it
        // when looking for the best, or start again from work that's worth points, lowest
        // percentage first, when looking for the worst.
        if best { return chosen }
        chosen = Array(candidates.sorted { ($0.possible == 0 ? 1 : 0, percent($0), $0.id) < ($1.possible == 0 ? 1 : 0, percent($1), $1.id) }.prefix(count))
        current = grade(chosen)
        if !current.isFinite { return chosen }
    }

    // A handful of rounds is normal; the limit only guards against a rounding error that keeps
    // two choices swapping.
    for _ in 0..<100 {
        let next = pick(against: current)
        let nextGrade = grade(next)
        guard best ? nextGrade > current : nextGrade < current else { break }
        if best, !nextGrade.isFinite { return next }
        chosen = next
        current = nextGrade
    }
    return chosen
}

/// An assignment's percentage. 0 when it's worth no points.
private func percent(_ work: ScoredWork) -> Double {
    work.possible > 0 ? work.score / work.possible : 0
}
