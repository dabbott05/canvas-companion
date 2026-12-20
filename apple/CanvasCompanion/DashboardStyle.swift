import CanvasKit
import SwiftUI

// Small building blocks and formatting shared by the dashboard's views.
// Their look follows src/renderer/src/styles.css, using system colors so light and dark mode work.

enum Palette {
    #if os(iOS)
    static let page = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    #else
    static let page = Color(nsColor: .windowBackgroundColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    #endif
    static let border = Color.secondary.opacity(0.2)
}

enum Tone {
    case ok, warn, danger, muted, accent

    var color: Color {
        switch self {
        case .ok: .green
        case .warn: .orange
        case .danger: .red
        case .muted: .secondary
        case .accent: .accentColor
        }
    }
}

extension Color {
    /// A "#RRGGBB" color, or gray if it isn't one.
    init(hex: String) {
        if let rgb = CourseColors.rgb(hex) {
            self.init(red: rgb.red, green: rgb.green, blue: rgb.blue)
        } else {
            self = .gray
        }
    }
}

/// Each course's color: the one picked in Canvas, or a palette color that looks different from those.
struct CoursePalette {
    private let colors: [Int: String]

    init(_ courses: [CourseSummary]) {
        colors = CourseColors.assign(courses)
    }

    func callAsFunction(_ courseID: Int?) -> Color {
        Color(hex: courseID.flatMap { colors[$0] } ?? CourseColors.neutral)
    }
}

struct Chip: View {
    let text: String
    let tone: Tone

    init(_ text: String, tone: Tone) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .foregroundStyle(tone.color)
            .background(tone.color.opacity(tone == .muted ? 0.12 : 0.15), in: Capsule())
    }
}

struct CourseDot: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: 9, height: 9).accessibilityHidden(true)
    }
}

/// A card-style section: "Coming up", "Missing", "Announcements".
struct Panel<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The subtitle goes under the title when both don't fit on one line.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.headline)
                    Spacer()
                    subtitleText
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    subtitleText
                }
            }
            .padding(.horizontal, 6)
            content
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    @ViewBuilder
    private var subtitleText: some View {
        if let subtitle {
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct StatTile: View {
    let value: Int
    let label: String
    var tone: Tone? = nil
    /// Three across an iPhone: less padding, so "announcements" fits on one line.
    var compact = false
    /// One tile a row, at the accessibility text sizes: the number, then the whole label beside it.
    var inline = false

    var body: some View {
        Group {
            if inline {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    number
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    number
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2, reservesSpace: false)
                        // Shrink a little on the smallest phones rather than split a word across lines.
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .padding(.horizontal, compact ? 10 : 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardBackground(cornerRadius: 10)
        .accessibilityElement(children: .combine)
    }

    private var number: some View {
        Text(value, format: .number)
            .font(.title2.weight(.semibold).monospacedDigit())
            .foregroundStyle(tone?.color ?? .primary)
    }
}

/// A message above the dashboard. The icon and the tinted background show the tone, and the text
/// stays the normal text color: orange text on the light orange tint was about 2:1 contrast.
struct Banner<Content: View>: View {
    let tone: Tone
    /// An SF Symbol, if not the tone's usual one.
    var systemImage: String?
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage ?? defaultImage)
                .foregroundStyle(tone.color)
                .accessibilityHidden(true)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(tone.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private var defaultImage: String {
        switch tone {
        case .danger: "exclamationmark.octagon.fill"
        case .warn: "exclamationmark.triangle.fill"
        case .ok, .muted, .accent: "info.circle.fill"
        }
    }
}

struct EmptyText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text).foregroundStyle(.secondary).padding(.horizontal, 6).padding(.vertical, 8)
    }
}

extension View {
    func cardBackground(cornerRadius: CGFloat = 12) -> some View {
        background(Palette.card, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Palette.border, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
    }
}

// MARK: - Labels and formatting

extension DueBadge {
    var label: String {
        switch self {
        case .excused: "Excused"
        case .graded: "Graded"
        case .submitted: "Submitted"
        case .submittedLate: "Submitted late"
        case .done: "Done"
        case .missing: "Missing"
        case .pastDue: "Past due"
        case .dueSoon: "Due soon"
        }
    }

    var tone: Tone {
        switch self {
        case .graded, .submitted, .submittedLate: .ok
        case .excused, .done: .muted
        case .missing, .pastDue: .danger
        case .dueSoon: .warn
        }
    }
}

extension ItemKind {
    var label: String {
        switch self {
        case .assignment: "Assignment"
        case .quiz: "Quiz"
        case .discussion: "Discussion"
        case .page: "Page"
        case .event: "Event"
        case .note: "To-do"
        case .peerReview: "Peer review"
        case .other: "Item"
        }
    }
}

enum Format {
    /// "40 pts", "12.5 pts".
    static func points(_ points: Double?) -> String? {
        points.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) pts" }
    }

    /// "Dec 6".
    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Today", "Tomorrow", "Yesterday", or "Monday, Dec 14".
    static func dayLabel(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day
        switch days {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default: return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        }
    }

    /// "just now", "5 min. ago", "3 days ago", or a date for anything older than a week.
    static func relative(_ date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        if abs(seconds) < 60 { return "just now" }
        if seconds >= 7 * 86_400 { return shortDate(date) }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: now)
    }

    /// "88.4%".
    static func score(_ score: Double) -> String {
        (score / 100).formatted(.percent.precision(.fractionLength(1)))
    }
}
