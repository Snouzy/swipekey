import Foundation

/// Distances as percentages of the trackpad, shown and typed in the settings window.
public enum Percent {
    /// What can be typed. Under 1% a finger that only rests would fire; past half the trackpad
    /// hardly any gesture gets there.
    public static let range = 0.01...0.5

    /// "5", "4.8", "12": one decimal at most, none when it's zero.
    public static func number(_ value: Double) -> String {
        let tenths = (value * 1000).rounded()
        return String(format: tenths.truncatingRemainder(dividingBy: 10) == 0 ? "%.0f" : "%.1f", tenths / 10)
    }

    public static func text(_ value: Double) -> String { number(value) + "%" }

    /// "5", "4.8", "4,8" or "5 %" as a distance, to a tenth of a percent. Nil when it isn't a
    /// number, or is out of `range`.
    public static func parse(_ text: String) -> Double? {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("%") { text = text.dropLast().trimmingCharacters(in: .whitespaces) }
        guard let typed = Double(text.replacingOccurrences(of: ",", with: ".")), typed.isFinite else { return nil }
        let value = (typed * 10).rounded() / 1000
        return range.contains(value) ? value : nil
    }
}
