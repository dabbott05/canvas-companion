import Foundation
import Testing
@testable import CanvasKit

@Suite("What-if grades and what you need")
struct WhatIfTests {
    @Test("What-if scores count like posted grades, even on excused work or work waiting for review")
    func applying() {
        let course = pointsCourse(
            gradeGroup(1, work(1, 8, of: 10), work(2, nil, of: 10), work(3, nil, of: 10, excused: true), work(4, 9, of: 10, pendingReview: true))
        )
        #expect(course.applying([:]) == course)
        #expect(course.grade().percent == 80)

        let whatIf = course.applying([2: 6, 3: 10, 4: 4, 99: 100])
        #expect(whatIf.groups[0].assignments.map(\.score) == [8, 6, 10, 4])
        #expect(whatIf.groups[0].assignments.allSatisfy { !$0.excused && !$0.pendingReview })
        #expect(whatIf.grade().percent == 70) // 28 of 40; the score for an assignment that isn't there is ignored
    }

    @Test("A what-if score moves a weighted total, and brings in a group with nothing graded yet")
    func projectedWeighted() {
        let course = weightedCourse(
            gradeGroup(1, weight: 40, work(1, 17, of: 20)),
            gradeGroup(2, weight: 60, work(2, nil, of: 100))
        )
        #expect(course.grade().percent == 85)
        #expect(course.applying([2: 90]).grade().percent == 88) // 85% × 40 + 90% × 60
        #expect(course.grade(with: [2], at: 50).percent == 64)
    }

    @Test("Remaining work: counts, is worth points, and has no grade yet or one waiting for review")
    func remaining() {
        let course = pointsCourse(
            gradeGroup(1, work(1, 8, of: 10), work(2, nil, of: 10), work(3, nil, of: 10, excused: true)),
            gradeGroup(2, work(4, 9, of: 10, pendingReview: true), work(5, nil, of: 0), work(6, nil, of: 10, counts: false))
        )
        #expect(course.remaining.map(\.id) == [2, 4])
    }

    @Test("One assignment: the lowest score that gets there, with Canvas's rounding (84.995% shows as 85%)")
    func oneItem() throws {
        let course = pointsCourse(gradeGroup(1, work(1, 80, of: 100)), gradeGroup(2, work(2, nil, of: 100)))
        let need = course.need(GradeTarget(percent: 85), on: [2])
        #expect(need.outcome == .needs(percent: 89.99, points: [2: 89.99]))
        #expect(need.items == [2])
        #expect(course.applying([2: 89.99]).grade().percent == 85)
        #expect(course.applying([2: 89.98]).grade().percent == 84.99)
        #expect(need.dropped.isEmpty && need.droppable.isEmpty)
    }

    @Test("One assignment worth a fraction of a point can need full marks exactly")
    func oddPoints() {
        let course = pointsCourse(gradeGroup(1, work(1, 10, of: 10), work(2, nil, of: 2.345)))
        let need = course.need(GradeTarget(percent: 100), on: [2])
        #expect(need.outcome == .needs(percent: 100, points: [2: 2.345]))
    }

    @Test("Several assignments: the lowest percent to get on each")
    func severalItems() throws {
        let course = pointsCourse(gradeGroup(1, work(1, 80, of: 100), work(2, nil, of: 50), work(3, nil, of: 50)))
        let need = course.need(GradeTarget(percent: 85), on: [2, 3, 2, 99])
        #expect(need.items == [2, 3]) // repeats and unknown assignments left out
        #expect(need.outcome == .needs(percent: 89.99, points: [2: 44.995, 3: 44.995]))
        #expect(course.grade(with: [2, 3], at: 89.99).percent == 85)
        #expect(course.grade(with: [2, 3], at: 89.98).percent == 84.99)
    }

    @Test("Already there even with zeros, or out of reach even with full marks")
    func guaranteedAndImpossible() {
        let course = pointsCourse(gradeGroup(1, work(1, 95, of: 100), work(2, nil, of: 10)))
        #expect(course.need(GradeTarget(percent: 85), on: [2]).outcome == .guaranteed(atWorst: 86.36)) // 95 of 110
        #expect(course.need(GradeTarget(percent: 96), on: [2]).outcome == .impossible(atBest: 95.45)) // 105 of 110

        // Work that doesn't count can't change anything.
        let notCounted = pointsCourse(gradeGroup(1, work(1, 50, of: 100), work(2, nil, of: 100, counts: false)))
        #expect(notCounted.need(GradeTarget(percent: 60), on: [2]).items.isEmpty)
        #expect(notCounted.need(GradeTarget(percent: 60), on: [2]).outcome == .impossible(atBest: 50))
    }

    @Test("A letter's target is the lowest percent that gets it, as Canvas compares it")
    func letterTarget() throws {
        let aMinus = try #require(GradeTarget(letter: "A-", in: .canvasDefault))
        #expect(aMinus.percent == 90)
        #expect(aMinus.letter == "A-")
        #expect(GradeTarget(letter: "Z", in: .canvasDefault) == nil)
        let odd = GradingScheme([.init("Pass", from: 0.545), .init("Fail", from: 0)])
        #expect(GradeTarget(letter: "Pass", in: odd)?.percent == 54.5)

        let course = pointsCourse(gradeGroup(1, work(1, 85, of: 100), work(2, nil, of: 100)))
        #expect(course.need(aMinus, on: [2]).outcome == .needs(percent: 94.99, points: [2: 94.99]))
        #expect(GradingScheme.canvasDefault.letter(for: course.applying([2: 94.99]).grade().percent!) == "A-")
    }

    @Test("Tradeoff: what the last one needs for each score on the others")
    func tradeoff() {
        // 80 of 100 so far, a 20-point quiz and a 100-point final left, aiming for 85% of 220.
        let course = pointsCourse(gradeGroup(1, work(1, 80, of: 100), work(2, nil, of: 20)), gradeGroup(2, work(3, nil, of: 100)))
        let rows = course.tradeoff(GradeTarget(percent: 85), solvingFor: 3, others: [2, 3], at: [100, 80, 60, 0])
        #expect(rows.map(\.othersPercent) == [100, 80, 60, 0])
        #expect(rows.map(\.need.outcome) == [
            .needs(percent: 86.99, points: [3: 86.99]),
            .needs(percent: 90.99, points: [3: 90.99]),
            .needs(percent: 94.99, points: [3: 94.99]),
            .impossible(atBest: 81.82) // 180 of 220
        ])
        #expect(rows.allSatisfy { $0.need.items == [3] })
    }

    @Test("Drop rules: which work they could leave out, and which they do at the answer")
    func drops() {
        // Quizzes are half the grade and drop the lowest; the exam is the other half at 90%.
        func course(neverDrop: Set<Int> = []) -> GradeBook {
            weightedCourse(
                gradeGroup(1, weight: 50, dropLowest: 1, neverDrop: neverDrop, work(1, 8, of: 10), work(2, 9, of: 10), work(3, nil, of: 10)),
                gradeGroup(2, weight: 50, work(4, 90, of: 100))
            )
        }
        // With a zero, the new quiz is dropped: 17 of 20 and 90%, so 87.5% is safe.
        let safe = course().need(GradeTarget(percent: 85), on: [3])
        #expect(safe.outcome == .guaranteed(atWorst: 87.5))
        #expect(safe.dropped == [3])
        #expect(safe.droppable == [3])

        // For 89%, quizzes need 88%: 8.6 on the new one, which drops the 8 instead.
        let needs = course().need(GradeTarget(percent: 89), on: [3])
        #expect(needs.outcome == .needs(percent: 86, points: [3: 8.6]))
        #expect(needs.dropped.isEmpty)
        #expect(needs.droppable == [3])

        // Never dropped, so a zero would count: it needs 7, with the 8 dropped, for 16 of 20.
        let kept = course(neverDrop: [3]).need(GradeTarget(percent: 85), on: [3])
        #expect(kept.droppable.isEmpty)
        #expect(kept.outcome == .needs(percent: 70, points: [3: 7]))
    }

    @Test("Scores to try are rounded up to hundredths, so they still get there, but never past full marks")
    func scoresToTry() {
        let course = pointsCourse(gradeGroup(1, work(1, 2, of: 10), work(2, nil, of: 10), work(3, nil, of: 2.345), work(4, nil, of: 10)))
        #expect(course.scoresToTry([2: 3.335, 3: 2.345, 4: 7]) == [2: 3.34, 3: 2.345, 4: 7])
        #expect(course.scoresToTry([2: 3.3300000000000001, 3: 2.3449]) == [2: 3.33, 3: 2.345])
        #expect(course.scoresToTry([2: 10.5]) == [2: 10.5]) // already past full marks (extra credit)

        // The same percent on each lands between hundredths (4.895 of 10), as in the review of #59.
        let need = course.need(GradeTarget(percent: 40), on: [2, 3, 4])
        guard case .needs(_, let points) = need.outcome else { Issue.record("expected an answer"); return }
        #expect(course.applying(course.scoresToTry(points)).grade().percent! >= 40)
    }

    @Test("A group that drops both its lowest and highest scores is flagged: more there can lower the grade")
    func dropsBoth() {
        let course = pointsCourse(
            gradeGroup(1, dropLowest: 1, dropHighest: 1, work(1, 80, of: 100), work(2, 17.5, of: 25), work(3, 80, of: 100), work(4, nil, of: 50)),
            gradeGroup(2, work(5, nil, of: 10))
        )
        let need = course.need(GradeTarget(percent: 79), on: [4])
        #expect(need.uncertain == [4])
        #expect(course.need(GradeTarget(percent: 79), on: [5]).uncertain.isEmpty)
        // Why: full marks aren't the best score here, so the search calls 79% out of reach.
        #expect(need.outcome == .impossible(atBest: 78))
        #expect(course.applying([4: 39]).grade().percent == 79.33)
    }

    @Test("Every answer gets there, and a hundredth less doesn't", arguments: 0..<300)
    func minimal(seed: Int) throws {
        var random = SeededRandom(seed: UInt64(seed))
        let book = random.book()
        let remaining = book.remaining.map(\.id)
        guard !remaining.isEmpty else { return }
        let target = GradeTarget(percent: Double(random.next(in: 5_000...10_500)) / 100)
        let single = [remaining[random.next(in: 0...(remaining.count - 1))]]

        for items in [single, remaining] {
            let need = book.need(target, on: items)
            func reaches(_ scores: [Int: Double]) -> Bool { (book.applying(scores).grade().percent ?? -1) >= target.percent }
            switch need.outcome {
            case .guaranteed:
                #expect(reaches(Dictionary(uniqueKeysWithValues: items.map { ($0, 0) })))
            case .impossible:
                #expect(!reaches(Dictionary(uniqueKeysWithValues: items.map { ($0, book.assignment($0)!.pointsPossible) })))
            case .needs(let percent, let points):
                #expect(reaches(points), "seed \(seed)")
                // As typed, rounded up to hundredths, it still gets there.
                if need.uncertain.isEmpty { #expect(reaches(book.scoresToTry(points)), "seed \(seed)") }
                if items.count == 1, let id = items.first, let score = points[id] {
                    // A hundredth of a point less; full marks may not be a whole hundredth.
                    let full = book.assignment(id)!.pointsPossible
                    let hundredths = score == full ? (full * 100).rounded(.up) : (score * 100).rounded()
                    #expect(!reaches([id: (hundredths - 1) / 100]), "seed \(seed)")
                } else {
                    let lower = book.grade(with: items, at: percent - 0.01).percent ?? -1
                    #expect(lower < target.percent, "seed \(seed)")
                }
            }
        }
    }
}

/// The same numbers every run, for the minimal-answer check.
private struct SeededRandom {
    var state: UInt64

    init(seed: UInt64) { state = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407 }

    mutating func next(in range: ClosedRange<Int>) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let span = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int((state >> 33) % span)
    }

    /// A course of 1–3 groups, weighted or not, some with drop rules, with some work graded.
    mutating func book() -> GradeBook {
        let pointChoices: [Double] = [5, 10, 12.5, 20, 25, 50, 100, 2.345]
        var id = 0
        let groups = (1...next(in: 1...3)).map { g in
            let assignments = (0..<next(in: 1...5)).map { _ in
                id += 1
                let points = pointChoices[next(in: 0...(pointChoices.count - 1))]
                let graded = next(in: 0...2) > 0
                let score = graded ? (points * Double(next(in: 0...100)) / 100) : nil
                return work(id, score, of: points)
            }
            return GradeBook.Group(
                id: g, name: "Group \(g)", weight: Double(next(in: 0...60)),
                dropLowest: next(in: 0...3) == 0 ? 1 : 0, dropHighest: next(in: 0...7) == 0 ? 1 : 0, assignments: assignments
            )
        }
        return GradeBook(weightedGroups: next(in: 0...1) == 1, groups: groups)
    }
}
