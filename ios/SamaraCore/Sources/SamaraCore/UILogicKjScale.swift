import Foundation

/// Build 5 UI logic (Job B). kJ VISUAL domains from the design spec, Rev 2 / Rev 2b.
/// These are design tokens for drawing, not science and not ratings. Every kJ axis, map
/// legend, glow color and sparkline top is generated from here; nothing else hard-codes them.
/// MERGE (5.01c): set the final values from Job A's real data distribution.
public enum UILogicKjScale {
    /// Fixed upper bound of the Day energy axis and the Week right-side energy axis.
    public static let scaleMax: Double = 10
    /// Day axis ticks, bottom to top: 0 / 2 / 4 / 6 / 8 / 10. The top one carries " kJ".
    public static let dayTickStep: Double = 2
    public static let legendMin: Double = 1
    public static let legendMax: Double = 8
    /// Ascending boundaries between the four sequential glow colors.
    public static let glowStops: [Double] = [2, 4, 6]
    public static let historySparklineMax: Double = 10
    /// "Peak" always means daylight hours, 06:00–18:00 local: clock hours 6 through 18.
    public static let daylightPeakHours: ClosedRange<Int> = 6...18

    public static var dayTicks: [Double] {
        Array(stride(from: 0, through: scaleMax, by: dayTickStep))
    }

    /// Tick labels bottom to top; only the top tick carries the unit: ["0","2",…,"10 kJ"].
    public static var dayTickLabels: [String] {
        let ticks = dayTicks
        return ticks.enumerated().map { index, value in
            index == ticks.count - 1 ? UILogicUnits.kjWhole(value) : "\(Int(value.rounded()))"
        }
    }

    /// Week right axis top tick, "10 kJ".
    public static var weekTopTickLabel: String { UILogicUnits.kjWhole(scaleMax) }
    public static var historyTopTickLabel: String { UILogicUnits.kjWhole(historySparklineMax) }

    /// The scale is FIXED. Values above the top clamp to the top edge (never silently clipped:
    /// see `capLabel`).
    public static func clamped(_ kj: Double, top: Double = scaleMax) -> Double {
        min(max(kj, 0), top)
    }

    /// 0…1 height on the fixed scale.
    public static func fraction(_ kj: Double, top: Double = scaleMax) -> Double {
        top > 0 ? clamped(kj, top: top) / top : 0
    }

    public static func isClamped(_ kj: Double, top: Double = scaleMax) -> Bool { kj > top }

    /// Cap label drawn at the top of the plot at the peak hour when the peak is off the scale:
    /// "▲ 31 kJ" (true value). nil when everything fits.
    public static func capLabel(peak: Double?, top: Double = scaleMax) -> String? {
        guard let peak, peak > top else { return nil }
        return "▲ \(UILogicUnits.kjWhole(peak))"
    }

    /// Index and value of the highest value above the scale, for placing the cap label.
    public static func capHour(values: [Double?], top: Double = scaleMax) -> (hour: Int, value: Double)? {
        var best: (Int, Double)?
        for (index, value) in values.enumerated() {
            guard let value, value > top else { continue }
            if best == nil || value > best!.1 { best = (index, value) }
        }
        return best.map { (hour: $0.0, value: $0.1) }
    }

    /// 0…3: which of the four sequential colors a value takes.
    public static func glowIndex(_ kj: Double) -> Int {
        var index = 0
        for stop in glowStops where kj >= stop { index += 1 }
        return index
    }

    /// Day map legend: "1 … 8+ kJ · ▲ dump · --- reef est."
    public static var dayLegend: String {
        "\(Int(legendMin)) … \(Int(legendMax))+ kJ · ▲ dump · --- reef est."
    }

    /// Week map legend: "7d day peak 1 … 8+ kJ · ▲ dump day · --- reef est."
    public static var weekLegend: String {
        "7d day peak \(Int(legendMin)) … \(Int(legendMax))+ kJ · ▲ dump day · --- reef est."
    }

    /// "Wave energy, 1 to 8 or more kilojoules"
    public static var spokenLegend: String {
        "Wave energy, \(Int(legendMin)) to \(Int(legendMax)) or more kilojoules"
    }

    /// "Wave energy, 0 to 10 kilojoules" (axis summary for VoiceOver).
    public static var spokenAxis: String {
        "wave energy, 0 to \(Int(scaleMax)) kilojoules"
    }

    /// Daylight (06:00–18:00) min and max of 24 hourly values.
    public static func daylightRange(_ hourly: [Double?]) -> (min: Double, max: Double)? {
        let values = hourly.enumerated().compactMap { index, value in
            daylightPeakHours.contains(index) ? value : nil
        }
        guard let low = values.min(), let high = values.max() else { return nil }
        return (min: low, max: high)
    }
}
