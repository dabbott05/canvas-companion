import CanvasKit
import SwiftUI

// What-if grades on the Grades page, and the "What do I need?" sheet (#6). Both work from the
// same grade engine as the Grades page, so the totals here follow the course's weights, drop
// rules and Canvas's rounding. What-if scores stay on the course's page while the app is open,
// and are never saved or sent to Canvas.

// MARK: - What-if rows

/// An assignment on the Grades page in what-if mode: a score to type in place of its grade.
struct WhatIfRow: View {
    let assignment: CourseAssignment
    /// Left out of the what-if total by the drop rules.
    let dropped: Bool
    @Binding var score: Double?

    @Environment(\.dynamicTypeSize) private var typeSize

    /// What-if scores only change work that counts and is worth points.
    private var points: Double? {
        guard assignment.counts, assignment.gradingType != .notGraded,
              let points = assignment.pointsPossible, points > 0
        else { return nil }
        return points
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        layout {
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
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            if let points {
                WhatIfField(name: assignment.name, points: points, actual: actual, score: $score)
            } else if let grade = Format.grade(assignment) {
                Text(grade).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
    }

    /// The score Canvas has, shown while there's no what-if score.
    private var actual: Double? {
        guard let submission = assignment.submission, !submission.excused, !submission.isGradeHidden else { return nil }
        return submission.score
    }

    /// What Canvas has for it now: "Graded: 38/40", "Not graded yet", "Dropped".
    private var caption: String {
        var parts: [String] = []
        if !assignment.counts {
            parts.append("Doesn't count toward the grade")
        } else if points == nil {
            parts.append("Not worth points")
        } else if let submission = assignment.submission, submission.excused {
            parts.append("Excused")
        } else if assignment.submission?.isGradeHidden == true {
            parts.append("Grade not posted yet")
        } else if let grade = Format.grade(assignment) {
            parts.append(assignment.submission?.state == .pendingReview ? "Waiting for review: \(grade)" : "Graded: \(grade)")
        } else {
            parts.append("Not graded yet")
        }
        if dropped { parts.append("Dropped") }
        return parts.joined(separator: " · ")
    }
}

/// A score to type, out of the assignment's points. Empty uses the score Canvas has.
private struct WhatIfField: View {
    let name: String
    let points: Double
    let actual: Double?
    @Binding var score: Double?

    @State private var text = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            TextField(actual.map(Format.number) ?? "–", text: $text)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .font(.callout.monospacedDigit())
                .frame(width: 72)
                .overlay {
                    if score != nil {
                        RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: 1.5)
                    }
                }
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .accessibilityLabel("What-if score for \(name), out of \(Format.number(points))")
            Text("/\(Format.number(points))")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .onAppear { text = score.map(Format.number) ?? "" }
        .onChange(of: text) { _, new in
            let trimmed = new.trimmingCharacters(in: .whitespaces)
            // Showing a score isn't typing one: 4.895 shows as 4.9 but stays 4.895.
            if let score, trimmed == Format.number(score) { return }
            if trimmed.isEmpty {
                score = nil
            } else if let value = Format.typedNumber(trimmed), value >= 0 {
                score = value
            }
        }
        // Reset and "fill" change the score from outside.
        .onChange(of: score) { _, new in
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            let typed = trimmed.isEmpty ? nil : Format.typedNumber(trimmed)
            if typed != new { text = new.map(Format.number) ?? "" }
        }
    }
}

extension Format {
    /// A number typed in the user's own way, like "44.5" or "44,5".
    static func typedNumber(_ text: String) -> Double? {
        guard let value = try? Double(text, format: .number), value.isFinite else { return nil }
        return value
    }
}

// MARK: - What do I need?

/// Pick a grade to aim for and the work that's left, and see what it takes.
struct GradeNeedSheet: View {
    let work: CourseWork
    let page: CoursePage

    @Environment(\.dismiss) private var dismiss

    enum Goal: Hashable {
        case letter(String)
        case percent
    }

    @State private var goal: Goal
    @State private var percentText = "90"
    @State private var selected: Set<Int>
    @State private var solveFor: Int?

    /// Every percent "the same on the others" is shown for.
    private static let tradeoffPercents: [Double] = [100, 90, 80, 70, 60]

    init(work: CourseWork, page: CoursePage) {
        self.work = work
        self.page = page
        let remaining = work.remaining
        // Work with a what-if score keeps it, unless that's all there is.
        let open = remaining.filter { page.whatIfScores[$0.id] == nil }
        _selected = State(initialValue: Set((open.isEmpty ? remaining : open).map(\.id)))
        _goal = State(initialValue: Self.defaultGoal(work, page))
        _solveFor = State(initialValue: remaining.max { ($0.pointsPossible ?? 0) < ($1.pointsPossible ?? 0) }?.id)
    }

    /// The letter above the one you'd have now: the top one when you have it, or the lowest
    /// when you're below them all.
    private static func defaultGoal(_ work: CourseWork, _ page: CoursePage) -> Goal {
        guard let scheme = work.scheme else { return .percent }
        let letters = scheme.rows.filter { $0.minimum > 0 }
        guard !letters.isEmpty else { return .percent }
        guard let now = work.book.applying(page.whatIfScores).grade().percent else { return .letter(letters[0].name) }
        guard let index = letters.firstIndex(where: { now >= GradeTarget(letter: $0.name, in: scheme)?.percent ?? 0 }) else {
            return .letter(letters[letters.count - 1].name)
        }
        return .letter(letters[max(index - 1, 0)].name)
    }

    // MARK: Working

    private var letters: [String] {
        work.scheme?.rows.filter { $0.minimum > 0 }.map(\.name) ?? []
    }

    private var target: GradeTarget? {
        switch goal {
        case .letter(let letter):
            return work.scheme.flatMap { GradeTarget(letter: letter, in: $0) }
        case .percent:
            guard let percent = Format.typedNumber(percentText.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)),
                  percent > 0
            else { return nil }
            return GradeTarget(percent: percent)
        }
    }

    /// The work it's for, in the Grades page's order.
    private var items: [CourseAssignment] {
        work.remaining.filter { selected.contains($0.id) }
    }

    /// The grade book with your what-if scores on everything else.
    private var book: GradeBook {
        work.book.applying(page.whatIfScores.filter { !selected.contains($0.key) })
    }

    private func name(_ id: Int) -> String {
        work.assignments.first { $0.id == id }?.name ?? "this"
    }

    private func names(_ ids: some Sequence<Int>) -> String {
        let ordered = work.remaining.map(\.id).filter(Set(ids).contains)
        return ordered.map(name).formatted(.list(type: .and))
    }

    private func gradeText(_ percent: Double?) -> String {
        guard let percent else { return "no grade" }
        let letter = work.scheme?.letter(for: percent).map { " (\($0))" } ?? ""
        return Format.percent(percent) + letter
    }

    // MARK: Layout

    var body: some View {
        NavigationStack {
            Form {
                goalSection
                if work.remaining.isEmpty {
                    Section {
                        Text("Every assignment that counts already has a grade, so there's nothing left to work out.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    itemsSection
                    if let target, !items.isEmpty {
                        let need = book.need(target, on: items.map(\.id))
                        answerSection(need)
                        // Only when it's in reach but not already there: otherwise every row says the same.
                        if items.count > 1, case .needs = need.outcome { tradeoffSection(target) }
                    }
                }
                notesSection
            }
            .formStyle(.grouped)
            .navigationTitle("What do I need?")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 580, minHeight: 560, idealHeight: 720)
        #endif
    }

    private var goalSection: some View {
        Section("Aim for") {
            if !letters.isEmpty {
                Picker("Grade", selection: $goal) {
                    ForEach(letters, id: \.self) { letter in
                        let percent = work.scheme.flatMap { GradeTarget(letter: letter, in: $0) }?.percent ?? 0
                        Text("\(letter) (from \(Format.percent(percent)))").tag(Goal.letter(letter))
                    }
                    Text("A percent").tag(Goal.percent)
                }
            }
            if goal == .percent {
                LabeledContent("Percent") {
                    HStack(spacing: 3) {
                        TextField("Percent", text: $percentText)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 90)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Text("%").foregroundStyle(.secondary)
                    }
                }
                if target == nil {
                    Text("Type a percent above 0.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var itemsSection: some View {
        Section {
            ForEach(work.remaining) { assignment in
                Toggle(isOn: Binding(
                    get: { selected.contains(assignment.id) },
                    set: { isOn in
                        if isOn { selected.insert(assignment.id) } else { selected.remove(assignment.id) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(assignment.name)
                        Text(itemCaption(assignment)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Work left")
        } footer: {
            if selected.isEmpty {
                Text("Pick the work to work out scores for.")
            } else if work.remaining.contains(where: { !selected.contains($0.id) && page.whatIfScores[$0.id] == nil }) {
                Text("Work you leave out isn't counted, as in the total Canvas shows now.")
            }
        }
    }

    private func itemCaption(_ assignment: CourseAssignment) -> String {
        var parts: [String] = []
        if let group = work.groups.first(where: { $0.id == assignment.groupID }) { parts.append(group.name) }
        if let points = assignment.pointsPossible { parts.append("\(Format.number(points)) pts") }
        if !selected.contains(assignment.id), let score = page.whatIfScores[assignment.id] {
            parts.append("what-if \(Format.number(score))")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func answerSection(_ need: GradeNeed) -> some View {
        Section("What you need") {
            switch need.outcome {
            case .guaranteed(let atWorst):
                Label {
                    Text("**Already there.** Even with zeros on \(items.count == 1 ? "it" : "all of these"), you'd have \(gradeText(atWorst)).")
                } icon: {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                }
            case .impossible(let atBest):
                Label {
                    Text("**Out of reach.** Full marks on \(items.count == 1 ? "it" : "all of these") would get you \(gradeText(atBest)).")
                } icon: {
                    Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                }
            case .needs(let percent, let exact):
                // As you'd type them: rounded up to hundredths, so they still get there.
                let points = book.scoresToTry(exact)
                if let item = items.first, items.count == 1, let score = points[item.id] {
                    Text("At least **\(Format.number(score))/\(Format.number(item.pointsPossible ?? 0))** (\(Format.percent(percent))) on \(item.name).")
                } else {
                    Text("At least **\(Format.percent(percent))** on each:")
                    ForEach(items) { item in
                        LabeledContent(item.name) {
                            Text("\(Format.number(points[item.id] ?? 0))/\(Format.number(item.pointsPossible ?? 0))").monospacedDigit()
                        }
                    }
                }
                Button("Try these scores", systemImage: "wand.and.stars") {
                    for (id, score) in points { page.whatIfScores[id] = score }
                    page.showsWhatIf = true
                    dismiss()
                }
            }
            dropNotes(need)
        }
    }

    @ViewBuilder
    private func dropNotes(_ need: GradeNeed) -> some View {
        if !need.dropped.isEmpty {
            let at = switch need.outcome {
            case .guaranteed: "With zeros, the drop rules would leave out"
            case .impossible: "With full marks, the drop rules would still leave out"
            case .needs: "At these scores, the drop rules leave out"
            }
            Label(
                "\(at) \(names(need.dropped)), so \(need.dropped.count == 1 ? "it doesn't" : "they don't") change the grade.",
                systemImage: "arrow.down.circle"
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        if !need.uncertain.isEmpty {
            Label(
                "\(names(need.uncertain)) \(need.uncertain.count == 1 ? "is" : "are") in a group that drops both its lowest and highest scores, where a higher score can sometimes lower your grade. Take this answer as a guide.",
                systemImage: "exclamationmark.triangle"
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        let maybe = need.droppable.subtracting(need.dropped)
        if !maybe.isEmpty {
            Label(
                "The drop rules could leave out \(names(maybe)), depending on your other scores in \(maybe.count == 1 ? "its" : "their") group.",
                systemImage: "arrow.down.circle"
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func tradeoffSection(_ target: GradeTarget) -> some View {
        let ids = items.map(\.id)
        let last = solveFor.flatMap { ids.contains($0) ? $0 : nil } ?? ids[ids.count - 1]
        let points = items.first { $0.id == last }?.pointsPossible ?? 0
        Section {
            Picker("Work out", selection: Binding(get: { last }, set: { solveFor = $0 })) {
                ForEach(items) { Text($0.name).tag($0.id) }
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Text("Others").font(.caption).foregroundStyle(.secondary)
                    Text(name(last)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                ForEach(book.tradeoff(target, solvingFor: last, others: ids, at: Self.tradeoffPercents)) { row in
                    GridRow {
                        Text(Format.percent(row.othersPercent)).monospacedDigit()
                        Group {
                            switch row.need.outcome {
                            case .guaranteed: Text("Already there").foregroundStyle(.green)
                            case .impossible: Text("Out of reach").foregroundStyle(.secondary)
                            case .needs(let percent, let scores):
                                Text("\(Format.number(book.scoresToTry(scores)[last] ?? 0))/\(Format.number(points)) (\(Format.percent(percent)))")
                                    .monospacedDigit()
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text("The same on the others")
        } footer: {
            Text("What \(name(last)) needs for each score on the rest.")
        }
    }

    @ViewBuilder
    private var notesSection: some View {
        let notes = notes
        if !notes.isEmpty {
            Section {
                ForEach(notes, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
            }
        }
    }

    private var notes: [String] {
        var notes: [String] = []
        let others = page.whatIfScores.keys.filter { !selected.contains($0) }.count
        if others > 0 {
            notes.append("Counts your what-if \(others == 1 ? "score" : "scores") on other work.")
        }
        if let differs = Format.gradeDiffers(work) {
            notes.append(differs)
        }
        let hidden = work.assignments.count { $0.submission?.isGradeHidden == true }
        if hidden > 0 {
            notes.append(hidden == 1
                ? "1 grade isn't posted yet, so it's left out."
                : "\(hidden) grades aren't posted yet, so they're left out.")
        }
        if work.hasGradingPeriods {
            notes.append("This course has grading periods. These answers are for the total of all of them together.")
        }
        return notes
    }
}

extension Format {
    /// A note when the app's own working of the grade differs from the total Canvas shows by more
    /// than rounding, since what-if totals start from the app's.
    static func gradeDiffers(_ work: CourseWork) -> String? {
        guard let canvas = work.canvasPercent, let ours = work.grade.percent, abs(canvas - ours) > 0.01 else { return nil }
        return "Canvas shows \(Format.percent(canvas)) and the app works out \(Format.percent(ours)) from the grades it can see, so these totals may be off by about that much."
    }
}
