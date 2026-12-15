import Foundation
import Testing
@testable import CanvasKit

func dueItem(
    _ id: String = "item",
    kind: ItemKind = .assignment,
    course: Int? = 1,
    due: Date,
    submitted: Bool = false,
    graded: Bool = false,
    late: Bool = false,
    missing: Bool = false,
    excused: Bool = false,
    markedDone: Bool = false
) -> DueItem {
    DueItem(
        id: id, kind: kind, title: id, courseID: course, courseName: "Course", dueAt: due, points: nil, url: nil,
        status: ItemStatus(submitted: submitted, graded: graded, late: late, missing: missing, excused: excused, markedDone: markedDone)
    )
}

@Suite("Due rules")
struct DueRulesTests {
    @Test("The week ends at midnight after day 7, in your time zone")
    func weekEnds() {
        #expect(weekEnd(after: fixtureNow, calendar: chicago) == isoDate("2026-12-16T06:00:00Z"))
        // Daylight saving starts on March 8, 2026: the week is an hour shorter, still ending at midnight.
        #expect(weekEnd(after: isoDate("2026-03-05T18:00:00Z"), calendar: chicago) == isoDate("2026-03-12T05:00:00Z"))
    }

    @Test("Counts open graded work due before the week ends, including past due today")
    func dueThisWeek() {
        let now = fixtureNow
        func counts(_ item: DueItem) -> Bool { item.isDueThisWeek(now: now, calendar: chicago) }

        #expect(counts(dueItem(due: isoDate("2026-12-09T14:00:00Z")))) // earlier today
        #expect(counts(dueItem(kind: .quiz, due: isoDate("2026-12-16T05:59:00Z"))))
        #expect(counts(dueItem(kind: .discussion, due: isoDate("2026-12-12T00:00:00Z"))))
        #expect(!counts(dueItem(due: isoDate("2026-12-16T06:00:00Z")))) // exactly at the end
        #expect(counts(dueItem(due: isoDate("2026-12-09T06:00:00Z")))) // midnight this morning
        #expect(!counts(dueItem(due: isoDate("2026-12-09T05:59:00Z")))) // 11:59 pm yesterday, still open
        #expect(!counts(dueItem(due: isoDate("2026-12-10T00:00:00Z"), submitted: true)))
        #expect(!counts(dueItem(due: isoDate("2026-12-10T00:00:00Z"), graded: true)))
        #expect(!counts(dueItem(due: isoDate("2026-12-10T00:00:00Z"), excused: true)))
        #expect(!counts(dueItem(due: isoDate("2026-12-10T00:00:00Z"), markedDone: true)))
        for kind in [ItemKind.peerReview, .event, .page, .note, .other] {
            #expect(!counts(dueItem(kind: kind, due: isoDate("2026-12-10T00:00:00Z"))))
        }
    }

    @Test("Coming up: everything from today on, and open graded work from earlier days")
    func comingUp() {
        func shown(_ item: DueItem) -> Bool { item.isComingUp(now: fixtureNow, calendar: chicago) }
        let today = isoDate("2026-12-09T06:00:00Z") // midnight this morning in Chicago
        let yesterday = isoDate("2026-12-09T05:59:00Z") // 11:59 pm yesterday

        // From midnight this morning, everything shows, finished or not.
        #expect(shown(dueItem(due: today, submitted: true)))
        #expect(shown(dueItem(kind: .event, due: today)))
        #expect(shown(dueItem(kind: .note, due: isoDate("2026-12-20T00:00:00Z"))))

        // Before that, only graded work that's still open. It shows as Past due.
        #expect(shown(dueItem(due: yesterday)))
        #expect(shown(dueItem(kind: .discussion, due: yesterday)))
        #expect(shown(dueItem(kind: .quiz, due: isoDate("2026-12-01T12:00:00Z"), missing: true)))
        #expect(!shown(dueItem(due: yesterday, submitted: true)))
        #expect(!shown(dueItem(due: yesterday, graded: true)))
        #expect(!shown(dueItem(due: yesterday, excused: true)))
        #expect(!shown(dueItem(due: yesterday, markedDone: true)))
        for kind in [ItemKind.peerReview, .event, .page, .note, .other] {
            #expect(!shown(dueItem(kind: kind, due: yesterday)))
        }
    }

    @Test("Badges: what already happened wins, then timing for graded work")
    func badges() {
        let now = fixtureNow
        let soon = now.addingTimeInterval(5 * 3600)
        func badge(_ item: DueItem) -> DueBadge? { item.badge(now: now) }

        #expect(badge(dueItem(due: soon, submitted: true, graded: true, excused: true)) == .excused)
        #expect(badge(dueItem(due: soon, submitted: true, graded: true)) == .graded)
        #expect(badge(dueItem(due: soon, submitted: true, late: true)) == .submittedLate)
        #expect(badge(dueItem(due: soon, submitted: true)) == .submitted)
        #expect(badge(dueItem(due: soon, missing: true, markedDone: true)) == .done)
        #expect(badge(dueItem(due: soon, missing: true)) == .missing)
        #expect(badge(dueItem(due: now.addingTimeInterval(-60))) == .pastDue)
        #expect(badge(dueItem(due: soon)) == .dueSoon)
        #expect(badge(dueItem(due: now.addingTimeInterval(3 * 86_400))) == nil)
        #expect(badge(dueItem(kind: .event, due: now.addingTimeInterval(-60))) == nil)
    }

    @Test("Newest first, then undated items in their original order")
    func newestFirst() {
        let items: [(String, Date?)] = [
            ("a", nil), ("b", isoDate("2026-01-01T00:00:00Z")), ("c", nil), ("d", isoDate("2026-03-01T00:00:00Z")), ("e", nil)
        ]
        #expect(sortedNewestFirst(items, by: { $0.1 }).map(\.0) == ["d", "b", "a", "c", "e"])
    }

    @Test("Reads Canvas dates with or without fractional seconds")
    func dates() {
        #expect(parseCanvasDate("2026-12-09T18:00:00Z") == fixtureNow)
        #expect(parseCanvasDate("2026-12-09T18:00:00.000Z") == fixtureNow)
        #expect(parseCanvasDate("") == nil)
        #expect(parseCanvasDate("next Tuesday") == nil)
        #expect(parseCanvasDate(nil) == nil)
    }
}
