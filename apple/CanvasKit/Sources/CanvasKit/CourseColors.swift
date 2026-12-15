import Foundation

/// Course colors as "#RRGGBB" strings. Ported from assignCourseColors in src/renderer/src/format.ts.
public enum CourseColors {
    /// For items with no course, like your own to-dos.
    public static let neutral = "#8a8f98"

    /// Fallback colors for courses without a color picked in Canvas.
    static let palette = ["#3b6fd8", "#c2410c", "#0f8a6a", "#9333ea", "#b4235a", "#0e7490", "#a16207", "#4f46e5"]

    /// Uses your Canvas course colors, and gives the rest palette colors that look different from those.
    public static func assign(_ courses: [CourseSummary]) -> [Int: String] {
        let takenHues = courses.compactMap { $0.color.flatMap(hue) }
        let free = palette.filter { color in
            let h = hue(color)!
            return takenHues.allSatisfy { taken in min(abs(h - taken), 360 - abs(h - taken)) > 20 }
        }
        var colors: [Int: String] = [:]
        var next = 0
        for course in courses {
            if let color = course.color {
                colors[course.id] = color
            } else {
                colors[course.id] = free.isEmpty ? palette[abs(course.id) % palette.count] : free[next % free.count]
                next += 1
            }
        }
        return colors
    }

    /// The hue (0–360) of a "#RRGGBB" color, or nil for grays and anything that isn't one.
    static func hue(_ hex: String) -> Double? {
        guard let (r, g, b) = rgb(hex) else { return nil }
        let maximum = max(r, g, b)
        let delta = maximum - min(r, g, b)
        guard delta > 0 else { return nil }
        let h = maximum == r ? ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            : maximum == g ? (b - r) / delta + 2
            : (r - g) / delta + 4
        return (h * 60 + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Red, green and blue from 0 to 1, for "#RRGGBB" or "RRGGBB".
    public static func rgb(_ hex: String) -> (red: Double, green: Double, blue: Double)? {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }
}
