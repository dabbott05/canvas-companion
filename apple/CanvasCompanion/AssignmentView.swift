import CanvasKit
import SwiftUI

/// One assignment: your grade, when it's due and how to hand it in, the class statistics, the
/// instructions, the rubric with your marks, and comments. Handing it in happens in Canvas.
struct AssignmentView: View {
    let courseID: Int
    let assignmentID: Int

    var body: some View {
        CourseSubpage(
            courseID: courseID,
            title: "Assignment",
            part: { $0.details(for: assignmentID) },
            isLoading: { $0.loadingAssignments.contains(assignmentID) },
            open: { await $0.openAssignment(assignmentID, in: $1) },
            refresh: { await $0.refreshAssignment(assignmentID, in: $1) },
            canvasURL: { course in
                course.url.appending(path: "assignments/\(assignmentID)")
            }
        ) { _, page, details in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                AssignmentDetailsView(
                    details: details,
                    groupName: page.work.value?.groups.first { $0.id == details.assignment.groupID }?.name,
                    now: context.date
                )
            }
        }
    }
}

private struct AssignmentDetailsView: View {
    let details: AssignmentDetails
    let groupName: String?
    let now: Date

    @Environment(\.openURL) private var openURL
    @State private var width: CGFloat = 0

    private var assignment: CourseAssignment { details.assignment }
    /// Two columns on iPad and Mac.
    private var isWide: Bool { width >= 760 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if isWide {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) { instructions; rubric; comments }
                    VStack(spacing: 16) { facts; statistics }.frame(width: 320)
                }
            } else {
                facts
                statistics
                instructions
                rubric
                comments
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    // MARK: Header: name, status and grade

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text([assignment.kind.label, groupName].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(assignment.name).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            }
            let chips = AssignmentChips(assignment: assignment, now: now)
            if !chips.items.isEmpty {
                HStack(spacing: 6) { chips }
            }
            gradeLine
            submissionLine
            if assignment.takesSubmissions {
                Button {
                    openURL(assignment.url)
                } label: {
                    Label(handInLabel, systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private var handInLabel: String {
        switch assignment.status(now: now) {
        case .open, .pastDue, .missing: "Submit in Canvas"
        default: "Open in Canvas"
        }
    }

    @ViewBuilder
    private var gradeLine: some View {
        if let submission = assignment.submission, submission.isGradeHidden {
            Label("Graded, but your instructor hasn't posted the grade yet.", systemImage: "eye.slash")
                .foregroundStyle(.secondary)
        } else if let grade = Format.grade(assignment) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(grade).font(.title.weight(.semibold).monospacedDigit())
                    // A letter or pass/fail grade, with its points beside it.
                    if assignment.gradingType != .points, let score = assignment.submission?.score, let points = assignment.pointsPossible {
                        Text("\(Format.number(score))/\(Format.number(points)) pts").foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Your grade: \(Format.gradeForVoiceOver(assignment) ?? grade)")
                if let deducted = assignment.submission?.pointsDeducted {
                    Text("Includes \(Format.number(deducted)) \(deducted == 1 ? "point" : "points") off for being late")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var submissionLine: some View {
        if let submittedAt = assignment.submission?.submittedAt {
            let attempt = assignment.submission?.attempt.flatMap { $0 > 1 ? " (attempt \($0))" : nil } ?? ""
            Text("Submitted \(Format.dateAndTime(submittedAt, now: now))\(attempt)")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Facts

    private var facts: some View {
        Panel(title: "Details") {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
                fact("Due", assignment.dueAt.map { Format.dateAndTime($0, now: now) } ?? "No due date")
                if let points = assignment.pointsPossible {
                    fact("Points", Format.number(points))
                }
                fact("Submitting", Format.submissionTypes(assignment.submissionTypes))
                if let available = Format.availability(from: assignment.unlockAt, until: assignment.lockAt, now: now) {
                    fact("Available", available)
                }
                if let attempts = assignment.allowedAttempts {
                    fact("Attempts", "\(attempts) allowed")
                }
                if !assignment.counts {
                    fact("Grade", "Doesn't count toward the course grade")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary).gridColumnAlignment(.leading)
            Text(value).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Class statistics

    @ViewBuilder
    private var statistics: some View {
        if let statistics = assignment.statistics {
            Panel(title: "Class statistics") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 0) {
                        stat("Mean", statistics.mean)
                        stat("High", statistics.high)
                        stat("Low", statistics.low)
                    }
                    if let median = statistics.median {
                        Text("Median \(Format.number(median))"
                             + (statistics.lowerQuartile.map { " · lower quartile \(Format.number($0))" } ?? "")
                             + (statistics.upperQuartile.map { " · upper quartile \(Format.number($0))" } ?? ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
    }

    private func stat(_ name: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Format.number(value)).font(.title3.weight(.semibold).monospacedDigit())
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Instructions

    private var instructions: some View {
        Panel(title: "Instructions") {
            VStack(alignment: .leading, spacing: 10) {
                if details.description.isEmpty {
                    Text("No instructions in Canvas.").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(details.description.enumerated()), id: \.offset) { _, paragraph in
                        Text(paragraph).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    // Until the app shows Canvas's HTML itself (#36).
                    Link("See links, images and formatting in Canvas", destination: assignment.url)
                        .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    // MARK: Rubric

    @ViewBuilder
    private var rubric: some View {
        if let rubric = details.rubric, !rubric.criteria.isEmpty {
            Panel(title: "Rubric", subtitle: rubricTotal(rubric)) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rubric.criteria) { criterion in
                        CriterionRow(criterion: criterion, hidePoints: rubric.hidePoints)
                        if criterion.id != rubric.criteria.last?.id {
                            Divider().padding(.horizontal, 6)
                        }
                    }
                }
            }
        }
    }

    /// "27/30 pts", "30 pts", or nil when the instructor hides points or the total.
    private func rubricTotal(_ rubric: Rubric) -> String? {
        guard !rubric.hidePoints, !rubric.hideScoreTotal, let possible = rubric.pointsPossible else { return nil }
        if let score = rubric.score { return "\(Format.number(score))/\(Format.number(possible)) pts" }
        return "\(Format.number(possible)) pts"
    }

    // MARK: Comments

    @ViewBuilder
    private var comments: some View {
        if !details.comments.isEmpty {
            Panel(title: "Comments") {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(details.comments) { comment in
                        VStack(alignment: .leading, spacing: 3) {
                            Text([comment.author, comment.postedAt.map { Format.relative($0, now: now) }].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(comment.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
    }
}

/// One rubric row: what's assessed, its ratings with yours marked, your points and the comment.
private struct CriterionRow: View {
    let criterion: Rubric.Criterion
    let hidePoints: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(criterion.description).fontWeight(.medium)
                    if let long = criterion.longDescription {
                        Text(long).font(.caption).foregroundStyle(.secondary)
                    }
                    if !criterion.countsTowardScore {
                        Text("Doesn't count toward the score").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if !hidePoints, let points = criterion.points {
                    Text(pointsText(points)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            if !criterion.ratings.isEmpty {
                // Wraps to more lines when the ratings don't fit on one.
                RatingsLayout(spacing: 6) {
                    ForEach(criterion.ratings) { rating in
                        ratingChip(rating)
                    }
                }
            }
            if let comments = criterion.assessment?.comments {
                Text(comments)
                    .font(.callout)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) { Rectangle().fill(.secondary.opacity(0.4)).frame(width: 2) }
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func pointsText(_ possible: Double) -> String {
        if let points = criterion.assessment?.points {
            return "\(Format.number(points))/\(Format.number(possible)) pts"
        }
        return "\(Format.number(possible)) pts"
    }

    private func ratingChip(_ rating: Rubric.Rating) -> some View {
        let chosen = criterion.assessment?.ratingID == rating.id
        let points = hidePoints ? nil : rating.points.map(Format.number)
        let label = points.map { "\(rating.description) · \($0)" } ?? rating.description
        return Text(label)
            .font(.caption.weight(chosen ? .semibold : .regular))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(chosen ? Color.accentColor : .secondary)
            .background(chosen ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                if chosen { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 1) }
            }
            .accessibilityLabel(chosen ? "\(label), your rating" : label)
    }
}

/// Lays chips out in rows, wrapping when the next one doesn't fit.
private struct RatingsLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: min(width, proposal.width ?? width), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let itemWidth = min(size.width, width)
            if !row.indices.isEmpty, row.width + spacing + itemWidth > width {
                rows.append(row)
                row = Row()
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + itemWidth
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

extension Format {
    /// "a file upload or a text entry", "on paper", "nothing".
    static func submissionTypes(_ types: [String]) -> String {
        let names: [String] = types.compactMap { type in
            switch type {
            case "online_upload": "a file upload"
            case "online_text_entry": "a text entry"
            case "online_url": "a website URL"
            case "media_recording": "a media recording"
            case "student_annotation": "an annotated document"
            case "online_quiz": "a quiz in Canvas"
            case "discussion_topic": "a discussion post"
            case "external_tool": "an external tool"
            case "on_paper": "on paper"
            case "none", "not_graded": nil
            default: type.replacingOccurrences(of: "_", with: " ")
            }
        }
        guard let last = names.last else { return "Nothing to hand in" }
        let text = names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " or " + last
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "Until Dec 12 at 11:59 PM", "From Dec 1 at 8:00 AM", "Dec 1 at 8:00 AM to Dec 12 at 11:59 PM".
    static func availability(from start: Date?, until end: Date?, now: Date) -> String? {
        switch (start, end) {
        case let (start?, end?): "\(dateAndTime(start, now: now)) to \(dateAndTime(end, now: now))"
        case let (start?, nil): "From \(dateAndTime(start, now: now))"
        case let (nil, end?): "Until \(dateAndTime(end, now: now))"
        case (nil, nil): nil
        }
    }
}
