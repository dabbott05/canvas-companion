import CanvasKit
import SwiftUI

// What the pages inside a course share: the frame around them (loading, errors, refresh) and
// the assignment row the Assignments and Grades pages both list.

/// A page inside a course that loads one part from Canvas: Assignments, Grades, or one
/// assignment. It finds the course and its page in the model, so it always shows the latest.
struct CourseSubpage<Value: Sendable, Content: View>: View {
    @Environment(AppModel.self) private var model

    let courseID: Int
    let title: String
    /// The part this page shows.
    let part: (CoursePage) -> CoursePart<Value>
    let isLoading: (CoursePage) -> Bool
    let open: (AppModel, CoursePage) async -> Void
    let refresh: (AppModel, CoursePage) async -> Void
    /// Where "Open in Canvas" goes.
    let canvasURL: (CourseSummary) -> URL
    @ViewBuilder let content: (CourseSummary, CoursePage, Value) -> Content

    var body: some View {
        if let data = model.dashboard, let course = data.courses.first(where: { $0.id == courseID }) {
            if let page = model.coursePage(for: course) {
                Frame(subpage: self, course: course, page: page)
            } else {
                ContentUnavailableView(
                    "Couldn't open this course",
                    systemImage: "key.slash",
                    description: Text("Your saved Canvas connection couldn't be read. Go back and refresh.")
                )
            }
        } else {
            ContentUnavailableView(
                "Course not found",
                systemImage: "questionmark.folder",
                description: Text("This course is no longer in your Canvas course list.")
            )
        }
    }

    private struct Frame: View {
        @Environment(AppModel.self) private var model
        @Environment(\.openURL) private var openURL

        let subpage: CourseSubpage
        let course: CourseSummary
        let page: CoursePage

        var body: some View {
            let part = subpage.part(page)
            let isBusy = subpage.isLoading(page)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let value = part.value {
                        banner(part.error)
                        subpage.content(course, page, value)
                    } else if part.isUnavailable {
                        ContentUnavailableView(
                            "Not available for this course",
                            systemImage: "lock",
                            description: Text("Canvas doesn't let you see this.")
                        )
                    } else if let error = part.error {
                        ContentUnavailableView {
                            Label(error.isUnreachable ? "Offline" : "Couldn't load this", systemImage: error.isUnreachable ? "wifi.slash" : "exclamationmark.triangle")
                        } description: {
                            Text(error.message)
                        } actions: {
                            Button(isBusy ? "Trying…" : "Try again") { Task { await subpage.refresh(model, page) } }
                                .disabled(isBusy)
                        }
                    } else {
                        ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(.top, 60)
                    }
                }
                .padding(16)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
                .environment(\.mediaLibrary, page.media)
            }
            .background(Palette.page)
            .navigationTitle(subpage.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if isBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Refresh", systemImage: "arrow.clockwise") { Task { await subpage.refresh(model, page) } }
                            .keyboardShortcut("r")
                    }
                    Button("Open in Canvas", systemImage: "arrow.up.right.square") { openURL(subpage.canvasURL(course)) }
                }
            }
            // In their own tasks, so leaving the page or letting go of the pull doesn't cut them short.
            .refreshable { await Task { await subpage.refresh(model, page) }.value }
            .task { await Task { await subpage.open(model, page) }.value }
        }

        /// What's on screen loaded before, but the last refresh didn't work.
        @ViewBuilder
        private func banner(_ error: CanvasError?) -> some View {
            if let error {
                if error.isUnreachable {
                    Banner(tone: .warn, systemImage: "wifi.slash") {
                        Text("**Offline.** Couldn't reach Canvas, so this may be out of date.")
                    }
                } else {
                    Banner(tone: .danger) { Text("Couldn't refresh: \(error.message)") }
                }
            }
        }
    }
}

/// Why something's locked, with a lock: for module items, pages, folders and files.
struct LockLine: View {
    let lock: ContentLock
    let now: Date
    var font: Font = .caption

    var body: some View {
        Label(Format.lock(lock, now: now), systemImage: "lock")
            .font(font)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
    }
}

// MARK: - Assignment rows

/// One assignment in a list, opening its own page.
struct AssignmentRow: View {
    let courseID: Int
    let assignment: CourseAssignment
    let now: Date
    /// Left out of the grade by the drop rules (Grades page).
    var dropped = false
    /// Show the class statistics under the row (Grades page).
    var showStatistics = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationRow(route: .assignment(courseID: courseID, assignmentID: assignment.id)) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: assignment.kind.systemImage)
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(assignment.name)
                        .fontWeight(.medium)
                        .foregroundStyle(dropped ? .secondary : .primary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    let chips = AssignmentChips(assignment: assignment, now: now, dropped: dropped)
                    if !chips.items.isEmpty || typeSize.isAccessibilitySize {
                        HStack(spacing: 6) {
                            if typeSize.isAccessibilitySize { grade }
                            chips
                        }
                    }
                    if showStatistics, let statistics = assignment.statistics {
                        Text(Format.statistics(statistics))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if !typeSize.isAccessibilitySize { grade }
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var grade: some View {
        if let text = Format.grade(assignment) {
            Text(text)
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(dropped ? .secondary : .primary)
                .strikethrough(dropped)
                .accessibilityLabel(Format.gradeForVoiceOver(assignment) ?? text)
        } else if let points = assignment.pointsPossible, assignment.gradingType != .notGraded,
                  assignment.status(now: now) != .excused {
            // Not graded yet: "–/20", the way Canvas shows it.
            Text("–/\(Format.number(points))")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("Not graded, out of \(Format.number(points))")
        }
    }

    private var meta: String {
        var parts: [String] = [Format.due(assignment.dueAt, now: now)]
        if let points = assignment.pointsPossible { parts.append(Format.points(points) ?? "") }
        if !assignment.counts { parts.append("Doesn't count toward the grade") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The status chips next to an assignment: what happened to it, then late, missing or dropped.
struct AssignmentChips: View {
    struct Item: Hashable {
        let label: String
        let tone: Tone
    }

    let items: [Item]

    init(assignment: CourseAssignment, now: Date, dropped: Bool = false) {
        var items: [Item] = []
        let status = assignment.status(now: now)
        if let chip = status.chip { items.append(chip) }
        if status == .open, let due = assignment.dueAt, due.timeIntervalSince(now) < 24 * 3600 {
            items.append(Item(label: "Due soon", tone: .warn))
        }
        if let submission = assignment.submission {
            if submission.late, !submission.excused { items.append(Item(label: "Late", tone: .warn)) }
            if submission.missing, status == .graded { items.append(Item(label: "Missing", tone: .danger)) }
        }
        if dropped { items.append(Item(label: "Dropped", tone: .muted)) }
        self.items = items
    }

    var body: some View {
        ForEach(items, id: \.self) { item in
            Chip(item.label, tone: item.tone)
        }
    }
}

extension AssignmentStatus {
    /// The chip for what happened to the work. Graded and still-to-do work have none: the grade
    /// or the due date says enough.
    var chip: AssignmentChips.Item? {
        switch self {
        case .excused: .init(label: "Excused", tone: .muted)
        case .gradeHidden: .init(label: "Not posted yet", tone: .muted)
        case .pendingReview: .init(label: "Waiting for review", tone: .muted)
        case .submitted: .init(label: "Submitted", tone: .ok)
        case .missing: .init(label: "Missing", tone: .danger)
        case .pastDue: .init(label: "Past due", tone: .danger)
        case .graded, .open, .nothingToSubmit: nil
        }
    }
}

extension ItemKind {
    var systemImage: String {
        switch self {
        case .quiz: "checklist"
        case .discussion: "bubble.left.and.bubble.right"
        default: "pencil.and.list.clipboard"
        }
    }
}

extension Format {
    /// "9.5", "40": up to 2 decimal places.
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }

    /// Your grade, the way Canvas shows it for the assignment's grading type: "38/40", "92%",
    /// "A-", "Complete". nil until there's one you can see.
    static func grade(_ assignment: CourseAssignment) -> String? {
        guard let submission = assignment.submission, !submission.excused,
              submission.score != nil || submission.grade != nil
        else { return nil }
        let points = submission.score.map { score in
            "\(number(score))/\(number(assignment.pointsPossible ?? 0))"
        }
        switch assignment.gradingType {
        case .points: return points ?? submission.grade
        case .percent: return submission.grade ?? points
        case .passFail:
            switch submission.grade {
            case "complete": return "Complete"
            case "incomplete": return "Incomplete"
            default: return submission.grade ?? points
            }
        case .letterGrade, .gpaScale: return submission.grade ?? points
        case .notGraded: return nil
        }
    }

    /// The grade said in words: "9 out of 10".
    static func gradeForVoiceOver(_ assignment: CourseAssignment) -> String? {
        guard assignment.gradingType == .points, let score = assignment.submission?.score else { return nil }
        return "\(number(score)) out of \(number(assignment.pointsPossible ?? 0))"
    }

    /// "Due Dec 10 at 11:59 PM", with the year when it isn't this year, or "No due date".
    static func due(_ date: Date?, now: Date) -> String {
        guard let date else { return "No due date" }
        return "Due \(dateAndTime(date, now: now))"
    }

    /// "Dec 10 at 11:59 PM", with the year when it isn't this year.
    static func dateAndTime(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let day = sameYear
            ? date.formatted(.dateTime.month(.abbreviated).day())
            : date.formatted(.dateTime.month(.abbreviated).day().year())
        return "\(day) at \(date.formatted(.dateTime.hour().minute()))"
    }

    /// "Class: mean 7.5, high 10, low 4".
    static func statistics(_ statistics: ScoreStatistics) -> String {
        "Class: mean \(number(statistics.mean)), high \(number(statistics.high)), low \(number(statistics.low))"
    }

    /// Why something's locked, in words: "Unlocks Dec 23 at 9:00 AM", "Unlocks once you've
    /// completed “Week 2”", "Closed Dec 1 at 11:59 PM", or just "Locked".
    static func lock(_ lock: ContentLock, now: Date) -> String {
        let lock = lock.asOf(now)
        let waitingFor: String? = if !lock.prerequisites.isEmpty {
            "once you've completed \(lock.prerequisites.map { "\u{201C}\($0)\u{201D}" }.formatted(.list(type: .and)))"
        } else if lock.afterPreviousItems {
            "once you've completed the items before it"
        } else if let module = lock.module {
            "with the module \u{201C}\(module)\u{201D}"
        } else {
            nil
        }
        switch (lock.unlockAt, waitingFor) {
        case let (date?, waiting?): return "Unlocks \(dateAndTime(date, now: now)), \(waiting)"
        case let (date?, nil): return "Unlocks \(dateAndTime(date, now: now))"
        case let (nil, waiting?): return "Unlocks \(waiting)"
        case (nil, nil):
            return lock.closedAt.map { "Closed \(dateAndTime($0, now: now))" } ?? "Locked"
        }
    }

    /// "40%" for a weight or a total, with up to 2 decimal places.
    static func percent(_ value: Double) -> String {
        (value / 100).formatted(.percent.precision(.fractionLength(0...2)))
    }
}
