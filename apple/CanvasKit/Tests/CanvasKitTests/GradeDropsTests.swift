import Foundation
import Testing
@testable import CanvasKit

@Suite("Grade drops")
struct GradeDropsTests {
    @Test("Drop lowest: with equal points, drops the lowest score")
    func dropLowest() {
        let grade = pointsCourse(gradeGroup(1, dropLowest: 1, work(1, 5, of: 10), work(2, 8, of: 10), work(3, 9, of: 10))).grade()
        #expect(grade.dropped == [1])
        #expect(grade.percent == 85)
    }

    @Test("Drop lowest keeps the best grade, which isn't always dropping the lowest percentage")
    func bestChoice() {
        // Dropping 0/1, the lowest percentage, would leave 59/110 (53.64%). Dropping 50/100 leaves 9/11.
        let grade = pointsCourse(gradeGroup(1, dropLowest: 1, work(1, 9, of: 10), work(2, 0, of: 1), work(3, 50, of: 100))).grade()
        #expect(grade.dropped == [3])
        #expect(grade.percent == 81.82)
    }

    @Test("Drop highest leaves the worst grade, which isn't always dropping the highest percentage")
    func dropHighest() {
        let equal = pointsCourse(gradeGroup(1, dropHighest: 1, work(1, 5, of: 10), work(2, 8, of: 10), work(3, 9, of: 10))).grade()
        #expect(equal.dropped == [3])
        #expect(equal.percent == 65)

        // Dropping 1/1, the highest percentage, would leave 95/110 (86.36%). Dropping 90/100 leaves 6/11.
        let mixed = pointsCourse(gradeGroup(1, dropHighest: 1, work(1, 1, of: 1), work(2, 90, of: 100), work(3, 5, of: 10))).grade()
        #expect(mixed.dropped == [2])
        #expect(mixed.percent == 54.55)
    }

    @Test("Never-drop work stays, and counts when choosing what else to drop")
    func neverDrop() {
        let lowest = pointsCourse(gradeGroup(1, dropLowest: 1, neverDrop: [1], work(1, 2, of: 10), work(2, 5, of: 10), work(3, 8, of: 10))).grade()
        #expect(lowest.dropped == [2])
        #expect(lowest.percent == 50)

        // On its own, 1/1 beats 80/100. Next to a 0/100 that can't be dropped, 80/100 helps more.
        let alone = pointsCourse(gradeGroup(1, dropLowest: 1, work(2, 1, of: 1), work(3, 80, of: 100))).grade()
        #expect(alone.dropped == [3])
        let beside = pointsCourse(gradeGroup(1, dropLowest: 1, neverDrop: [1], work(1, 0, of: 100), work(2, 1, of: 1), work(3, 80, of: 100))).grade()
        #expect(beside.dropped == [2])
        #expect(beside.percent == 40)

        let nothingElse = pointsCourse(gradeGroup(1, dropLowest: 1, neverDrop: [1], work(1, 2, of: 10))).grade()
        #expect(nothingElse.dropped.isEmpty)
    }

    @Test("Always keeps at least one, and skips drop highest when both rules would drop everything")
    func tooManyDrops() {
        let lowest = pointsCourse(gradeGroup(1, dropLowest: 5, work(1, 5, of: 10), work(2, 8, of: 10), work(3, 9, of: 10))).grade()
        #expect(lowest.dropped == [1, 2])
        #expect(lowest.percent == 90)

        let both = pointsCourse(gradeGroup(1, dropLowest: 2, dropHighest: 1, work(1, 5, of: 10), work(2, 8, of: 10), work(3, 9, of: 10))).grade()
        #expect(both.dropped == [1, 2])
        #expect(both.percent == 90)

        let middle = pointsCourse(gradeGroup(1, dropLowest: 1, dropHighest: 1, work(1, 5, of: 10), work(2, 8, of: 10), work(3, 9, of: 10))).grade()
        #expect(middle.dropped == [1, 3])
        #expect(middle.percent == 80)
    }

    @Test("Drops after leaving out ungraded work, so the current and final grades can drop different work")
    func dropsAfterScope() {
        let course = pointsCourse(gradeGroup(1, dropLowest: 1, work(1, nil, of: 10), work(2, 5, of: 10), work(3, 9, of: 10)))
        #expect(course.grade(.current).dropped == [2])
        #expect(course.grade(.current).percent == 90)
        #expect(course.grade(.final).dropped == [1])
        #expect(course.grade(.final).percent == 70)
    }

    @Test("Excused work isn't dropped, because it doesn't count at all")
    func excusedNotDropped() {
        let grade = pointsCourse(gradeGroup(1, dropLowest: 1, work(1, nil, of: 10, excused: true), work(2, 5, of: 10), work(3, 9, of: 10))).grade()
        #expect(grade.dropped == [2])
    }

    @Test("Ties keep the earlier assignment")
    func ties() {
        let lowest = pointsCourse(gradeGroup(1, dropLowest: 1, work(1, 8, of: 10), work(2, 8, of: 10), work(3, 9, of: 10))).grade()
        #expect(lowest.dropped == [2])
        let highest = pointsCourse(gradeGroup(1, dropHighest: 1, work(1, 9, of: 10), work(2, 9, of: 10), work(3, 5, of: 10))).grade()
        #expect(highest.dropped == [2])
    }

    @Test("Extra credit only: there's no percentage, so it drops by score")
    func extraCreditOnly() {
        let grade = pointsCourse(gradeGroup(1, dropLowest: 1, work(1, 1, of: 0), work(2, 3, of: 0), work(3, 2, of: 0))).grade()
        #expect(grade.dropped == [1])
        #expect(grade.groups[0].score == 5)
        #expect(grade.groups[0].percent == nil)
    }

    @Test("With 0-point work, Canvas can keep a 0-point assignment over better work")
    func zeroPointKept() {
        // Keeping 8/16 would leave 50%. Canvas's search keeps the 0/0, so the group has no grade.
        let grade = pointsCourse(gradeGroup(1, dropLowest: 2, work(1, 0, of: 0), work(2, 2, of: 20), work(3, 8, of: 16))).grade()
        #expect(grade.dropped == [2, 3])
        #expect(grade.percent == nil)
    }

    @Test("Drop highest with 0-point work: Canvas keeps the work worth points")
    func zeroPointDropHighest() {
        let grade = pointsCourse(gradeGroup(1, dropHighest: 1, work(1, 9, of: 100), work(2, 0, of: 0))).grade()
        #expect(grade.dropped == [2])
        #expect(grade.percent == 9)
    }

    @Test("With 0-point work, Canvas's search can stop short of the best choice")
    func searchStopsShort() {
        // Keeping 1.5/0 next to the never-dropped 4/2.5 would make 220%. Canvas's search only
        // looks up to about 104% here, so it keeps 7/5: 11/7.5, 146.67%.
        let grade = pointsCourse(gradeGroup(1, dropLowest: 2, neverDrop: [4], work(1, 1.5, of: 0), work(2, 17, of: 33.3), work(3, 7, of: 5), work(4, 4, of: 2.5))).grade()
        #expect(grade.dropped == [1, 2])
        #expect(grade.percent == 146.67)
    }

    @Test("Exact ties keep the earlier assignment, which can change a points total")
    func exactTie() {
        // 80/100 and 4/5 are both 80%, so the group is 80% either way, but the course total isn't.
        let bigFirst = pointsCourse(gradeGroup(1, dropLowest: 1, work(1, 80, of: 100), work(2, 4, of: 5)), gradeGroup(2, work(3, 10, of: 10))).grade()
        #expect(bigFirst.dropped == [2])
        #expect(bigFirst.percent == 81.82) // 90 of 110
        let smallFirst = pointsCourse(gradeGroup(1, dropLowest: 1, work(1, 4, of: 5), work(2, 80, of: 100)), gradeGroup(2, work(3, 10, of: 10))).grade()
        #expect(smallFirst.dropped == [2])
        #expect(smallFirst.percent == 93.33) // 14 of 15
    }

    @Test("Drop highest: ties keep the order the drop lowest step ranked the work in")
    func tieAfterFirstStep() {
        // Once drop lowest takes out 4.5/17.5, Canvas's search sees 0/0 and 103.5/100 as tied
        // for drop highest, and keeps 103.5/100, which the first step ranked higher.
        let grade = pointsCourse(gradeGroup(1, dropLowest: 1, dropHighest: 1, work(1, 0, of: 0), work(2, 4.5, of: 17.5), work(3, 103.5, of: 100))).grade()
        #expect(grade.dropped == [1, 2])
        #expect(grade.percent == 103.5)
    }

    @Test("Never-drop 0-point work can count twice, as in Canvas")
    func neverDropCountedTwice() {
        // Only 0/10 is worth points, and drop lowest takes it out. Choosing what drop highest
        // keeps from what's left, Canvas picks the never-dropped 5/0 too, so its 5 points count
        // twice.
        let grade = pointsCourse(gradeGroup(1, dropLowest: 1, dropHighest: 1, neverDrop: [9], work(1, 3, of: 0), work(2, 0, of: 10), work(3, 2, of: 0), work(9, 5, of: 0))).grade()
        #expect(grade.dropped == [1, 2, 3])
        #expect(grade.groups[0].score == 10)
    }

    @Test("Finds the best choice when every assignment is worth points, on many made-up groups")
    func matchesEveryChoice() {
        // Canvas's search, and so this one, only promises the best choice when every assignment
        // is worth points. The tests above cover what happens with 0-point work.
        // A simple generator, so failures repeat.
        var seed: UInt64 = 0x2545_F491_4F6C_DD1D
        func next(_ range: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(range))
        }
        for _ in 0..<2000 {
            let count = 2 + next(6)
            let work = (0..<count).map { i in
                let possible = Double([1, 5, 10, 20, 100][next(5)])
                return ScoredWork(id: i + 1, score: Double(next(Int(possible) + 3)), possible: possible)
            }
            let neverDrop: Set<Int> = next(3) == 0 ? [1] : []
            let lowest = next(3), highest = next(2)
            let kept = keptAfterDrops(work, dropLowest: lowest, dropHighest: highest, neverDrop: neverDrop)
            let possible = bruteForce(work, dropLowest: lowest, dropHighest: highest, neverDrop: neverDrop)
            #expect(possible.contains(ratio(kept)), "\(work) lowest \(lowest) highest \(highest) never \(neverDrop)")
            if lowest == 0 || highest == 0 {
                #expect(possible.count == 1)
            }
        }
    }
}

/// Points over possible, for comparing choices.
private func ratio(_ work: [ScoredWork]) -> Double {
    let score = work.reduce(0) { $0 + $1.score }, possible = work.reduce(0) { $0 + $1.possible }
    return (score / possible * 1e9).rounded() / 1e9
}

/// The best grade after dropping the lowest, then the worst after dropping the highest, found by
/// trying every choice. When several choices tie for the best in the first step, each can lead
/// to a different worst in the second, and Canvas breaks such ties its own way, so this returns
/// every grade a tie could lead to. With only one of the rules there's exactly one.
private func bruteForce(_ work: [ScoredWork], dropLowest: Int, dropHighest: Int, neverDrop: Set<Int>) -> Set<Double> {
    guard dropLowest > 0 || dropHighest > 0 else { return [ratio(work)] }
    let fixed = work.filter { neverDrop.contains($0.id) }
    let droppable = work.filter { !neverDrop.contains($0.id) }
    guard !droppable.isEmpty else { return [ratio(fixed)] }
    let lowest = min(dropLowest, droppable.count - 1)
    let highest = lowest + dropHighest >= droppable.count ? 0 : dropHighest
    func subsets(_ items: [ScoredWork], of size: Int) -> [[ScoredWork]] {
        guard size > 0 else { return [[]] }
        guard let first = items.first else { return [] }
        let rest = Array(items.dropFirst())
        return subsets(rest, of: size - 1).map { [first] + $0 } + subsets(rest, of: size)
    }
    // Every set the first step could keep that's as good as the best, then the worst the second
    // step can make of each.
    let afterLowest = subsets(droppable, of: droppable.count - lowest)
    let best = afterLowest.map { ratio($0 + fixed) }.max()!
    let candidates = afterLowest.filter { ratio($0 + fixed) == best }
    return Set(candidates.map { kept in
        subsets(kept, of: kept.count - highest).map { ratio($0 + fixed) }.min()!
    })
}
