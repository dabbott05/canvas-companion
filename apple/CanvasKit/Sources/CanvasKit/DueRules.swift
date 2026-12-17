import Foundation

// What counts as "due this week", and the status shown next to each upcoming item.
// Ported from src/shared/due.ts and statusChip in Dashboard.tsx. The dashboard builder uses
// these for each course's count and the dashboard screen for the top stat, so they always agree.

extension ItemKind {
    /// Assignments, quizzes and discussions: work you hand in. Events, pages, peer reviews and to-dos aren't.
    public var isGradedWork: Bool {
        switch self {
        case .assignment, .quiz, .discussion: true
        case .page, .event, .note, .peerReview, .other: false
        }
    }
}

/// Midnight at the end of the 7th day, counting today as day 1.
public func weekEnd(after now: Date, calendar: Calendar = .current) -> Date {
    let today = calendar.startOfDay(for: now)
    return calendar.date(byAdding: .day, value: 7, to: today) ?? today.addingTimeInterval(7 * 86_400)
}

extension DueItem {
    /// Still needs doing: not submitted, graded, excused or marked done.
    public var isOpen: Bool { status.isOpen }

    /// Open graded work due from the start of today to the end of day 7, so anything past due
    /// earlier today counts, but not work from before today (in a dashboard saved days ago).
    public func isDueThisWeek(now: Date, calendar: Calendar = .current) -> Bool {
        isOpen && kind.isGradedWork
            && dueAt >= calendar.startOfDay(for: now)
            && dueAt < weekEnd(after: now, calendar: calendar)
    }

    /// Whether it belongs in "Coming up": anything due from the start of today, plus open graded
    /// work from earlier days. A fresh sync starts at today, but a dashboard saved days ago (or left
    /// open overnight) still has earlier days. Finished work from then is left out, and so is
    /// anything that isn't graded work (events, to-dos, peer reviews). Work still to hand in stays,
    /// marked Past due, because the saved Missing list is from before it was due.
    public func isComingUp(now: Date, calendar: Calendar = .current) -> Bool {
        dueAt >= calendar.startOfDay(for: now) || (isOpen && kind.isGradedWork)
    }

    /// The status to show next to the item, if any. What already happened wins over timing.
    public func badge(now: Date) -> DueBadge? {
        if status.excused { return .excused }
        if status.graded { return .graded }
        if status.submitted { return status.late ? .submittedLate : .submitted }
        if status.markedDone { return .done }
        if status.missing { return .missing }
        guard kind.isGradedWork else { return nil }
        let hoursLeft = dueAt.timeIntervalSince(now) / 3600
        if hoursLeft < 0 { return .pastDue }
        if hoursLeft < 24 { return .dueSoon }
        return nil
    }
}

/// The short status next to an item in "Coming up".
public enum DueBadge: Sendable, Equatable {
    case excused, graded, submitted, submittedLate, done, missing, pastDue, dueSoon
}

/// Sorts newest first, then everything without a date, in the order it came in (Swift's sort is stable).
func sortedNewestFirst<T>(_ items: [T], by date: (T) -> Date?) -> [T] {
    items.sorted { a, b in
        switch (date(a), date(b)) {
        case let (x?, y?): x > y
        case (.some, nil): true
        case (nil, _): false
        }
    }
}
