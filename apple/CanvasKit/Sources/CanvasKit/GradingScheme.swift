import Foundation

/// A course's grading scheme: the lowest percent for each letter grade (or whatever the course
/// calls its grades), like "A from 94%, A- from 90%".
public struct GradingScheme: Sendable, Equatable {
    public struct Row: Sendable, Equatable {
        public var name: String
        /// The lowest grade for this row, from 0 to 1, as Canvas gives it: 0.94 for 94%.
        public var minimum: Double

        public init(_ name: String, from minimum: Double) {
            self.name = name
            self.minimum = minimum
        }
    }

    /// Highest first.
    public let rows: [Row]

    public init(_ rows: [Row]) {
        // Canvas lists schemes highest first, and picks the first row a grade reaches.
        self.rows = rows.sorted { $0.minimum > $1.minimum }
    }

    /// Canvas's default scheme, for courses that turn grading schemes on without choosing one.
    public static let canvasDefault = GradingScheme([
        Row("A", from: 0.94), Row("A-", from: 0.90),
        Row("B+", from: 0.87), Row("B", from: 0.84), Row("B-", from: 0.80),
        Row("C+", from: 0.77), Row("C", from: 0.74), Row("C-", from: 0.70),
        Row("D+", from: 0.67), Row("D", from: 0.64), Row("D-", from: 0.61),
        Row("F", from: 0)
    ])

    /// The grade for a percent, picked the way Canvas does: the first row whose minimum the
    /// percent reaches, rounded to 4 decimal places, or the lowest row. So 89.99 is a B+ in the
    /// default scheme, and 90 is an A-.
    public func letter(for percent: Double) -> String? {
        guard percent.isFinite, !rows.isEmpty else { return nil }
        let score = max(canvasRounded(percent, places: 4), 0)
        let row = rows.first { score >= Self.threshold($0.minimum) } ?? rows[rows.count - 1]
        return row.name
    }

    /// A row's minimum as a percent with 4 significant digits, as Canvas compares it, so that
    /// 0.545 is 54.5 and not 54.50000000000001.
    private static func threshold(_ minimum: Double) -> Double {
        let percent = minimum * 100
        guard percent.isFinite, percent != 0 else { return 0 }
        let wholeDigits = Int((log10(abs(percent))).rounded(.down)) + 1
        return Decimal(written: percent).rounded(places: 4 - wholeDigits).double
    }
}
