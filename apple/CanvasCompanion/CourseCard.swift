import CanvasKit
import SwiftUI

/// One course: grade, category weights, syllabus and what's due. Tapping it filters the
/// dashboard to the course. Ported from CourseCard in src/renderer/src/Dashboard.tsx.
struct CourseCard: View {
    let course: CourseSummary
    let color: Color
    /// Why the course is normally hidden, shown when you're viewing all courses.
    let note: String?
    let isSelected: Bool
    let isDimmed: Bool
    let onOpen: () -> Void
    /// Shows only this course's work on the dashboard, or everything again.
    let onFilter: () -> Void

    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    /// At the accessibility text sizes the card is full width, and its text wraps instead of
    /// being cut to a few letters.
    private var isLargeText: Bool { typeSize.isAccessibilitySize }

    private var weightedGroups: [GradeGroup] {
        course.groups.filter { ($0.weight ?? 0) > 0 }
    }

    /// The code, unless the name already starts with it; then the term.
    private var subtitle: String {
        if !course.code.isEmpty && !course.name.contains(course.code) { return course.code }
        return course.term ?? course.code
    }

    private var filterLabel: String { isSelected ? "Show all courses' work" : "Show only this course's work" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            grade
            weights
            Spacer(minLength: 0)
            Divider()
            footer
        }
        .padding(EdgeInsets(top: 14, leading: 18, bottom: 12, trailing: 14))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .leading) {
            Rectangle().fill(color).frame(width: 5)
        }
        .background(Palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isSelected ? color : Palette.border, lineWidth: isSelected ? 2 : 0.5)
        }
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .opacity(isDimmed ? 0.55 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture(perform: onOpen)
        .contextMenu {
            Button("Open course", systemImage: "book", action: onOpen)
            Button(filterLabel, systemImage: "line.3.horizontal.decrease", action: onFilter)
        }
        .animation(.snappy(duration: 0.2), value: isSelected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(course.name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Opens the course")
        .accessibilityAction(.default, onOpen)
        .accessibilityAction(named: filterLabel, onFilter)
    }

    @ViewBuilder
    private var header: some View {
        if isLargeText {
            // The button beside the term, so the name gets the card's whole width.
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top, spacing: 8) {
                    termLine
                    Spacer(minLength: 0)
                    openButton
                }
                courseName
            }
        } else {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    termLine
                    courseName
                }
                Spacer(minLength: 0)
                openButton
            }
        }
    }

    private var termLine: some View {
        Group {
            if let note {
                Text("\(subtitle.uppercased()) · \(Text(note).foregroundStyle(.orange))")
            } else {
                Text(subtitle.uppercased())
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(isLargeText ? nil : 1)
    }

    private var courseName: some View {
        Text(course.name)
            .font(.headline)
            .lineLimit(isLargeText ? nil : 1)
            .help(course.name)
    }

    private var openButton: some View {
        Button {
            openURL(course.url)
        } label: {
            Image(systemName: "arrow.up.right.square")
                .imageScale(.large)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help("Open in Canvas")
        .accessibilityLabel("Open \(course.name) in Canvas")
    }

    @ViewBuilder
    private var grade: some View {
        if let score = course.score {
            // The letter goes under the score when both don't fit on one line.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { scoreText(score); letterBadge }
                VStack(alignment: .leading, spacing: 4) { scoreText(score); letterBadge }
            }
            .frame(minHeight: 34, alignment: .leading)
        } else {
            Text(course.gradesHidden ? "Grade hidden by instructor" : "No grades yet")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(minHeight: 34, alignment: .leading)
        }
    }

    private func scoreText(_ score: Double) -> some View {
        Text(Format.score(score))
            .font(.title.weight(.semibold).monospacedDigit())
    }

    @ViewBuilder
    private var letterBadge: some View {
        if let letter = course.grade {
            Text(letter)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 1)
                .foregroundStyle(color.mix(with: .primary, by: 0.3))
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    @ViewBuilder
    private var weights: some View {
        if course.weighted && !weightedGroups.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                WeightBar(weights: weightedGroups.map { $0.weight ?? 0 }, color: color)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(weightedGroups.enumerated()), id: \.offset) { _, group in
                        if isLargeText {
                            // The weight under the name, so neither is squeezed.
                            VStack(alignment: .leading, spacing: 0) {
                                Text(group.name)
                                Text(weightText(group)).foregroundStyle(.secondary).monospacedDigit()
                            }
                            .font(.caption)
                            .padding(.bottom, 4)
                        } else {
                            HStack(spacing: 8) {
                                Text(group.name).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(weightText(group)).foregroundStyle(.secondary).monospacedDigit()
                            }
                            .font(.caption)
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(course.groups.isEmpty ? "No grade categories set up in Canvas" : "Points-based: no category weights in Canvas")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func weightText(_ group: GradeGroup) -> String {
        let percent = "\((group.weight ?? 0).formatted(.number))%"
        return group.dropLowest > 0 ? "\(percent) · drops \(group.dropLowest) lowest" : percent
    }

    @ViewBuilder
    private var footer: some View {
        if isLargeText {
            VStack(alignment: .leading, spacing: 6) {
                syllabusChip
                HStack(spacing: 10) { counts }
            }
            .font(.caption)
        } else {
            HStack(spacing: 10) {
                syllabusChip
                Spacer(minLength: 0)
                counts
            }
            .font(.caption)
            .lineLimit(1)
        }
    }

    private var syllabusChip: some View {
        Chip(
            course.syllabus == .text ? "Syllabus page" : course.syllabus == .file ? "Syllabus file" : "No syllabus page",
            tone: course.syllabus == .none ? .muted : .ok
        )
    }

    @ViewBuilder
    private var counts: some View {
        if course.dueThisWeek > 0 {
            Text("\(course.dueThisWeek) due")
                .foregroundStyle(.secondary)
                .help("Due in the next 7 days")
                .accessibilityLabel("\(course.dueThisWeek) due in the next 7 days")
        }
        if course.missingCount > 0 {
            Text("\(course.missingCount) missing").foregroundStyle(.red)
        }
    }
}

/// Each category's share of the grade as a segment, in the course's color.
private struct WeightBar: View {
    let weights: [Double]
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let total = max(weights.reduce(0, +), 1)
            let gaps = CGFloat(max(weights.count - 1, 0)) * 2
            HStack(spacing: 2) {
                ForEach(Array(weights.enumerated()), id: \.offset) { index, weight in
                    Rectangle()
                        .fill(color.opacity(opacity(position: index + 1)))
                        .frame(width: max(proxy.size.width - gaps, 0) * weight / total)
                }
            }
        }
        .frame(height: 6)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .accessibilityHidden(true)
    }

    /// Alternating shades, so neighbouring categories are easy to tell apart.
    private func opacity(position: Int) -> Double {
        position.isMultiple(of: 3) ? 0.4 : position.isMultiple(of: 2) ? 0.65 : 1
    }
}
