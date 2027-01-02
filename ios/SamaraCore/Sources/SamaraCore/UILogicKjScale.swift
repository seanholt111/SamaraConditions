import Foundation

/// Build 5 UI logic (Job B). kJ VISUAL domains from the design spec, Rev 2 / Rev 2b.
/// These are design tokens for drawing, not science and not ratings. Every kJ axis, map
/// legend, glow color and sparkline top is generated from here; nothing else hard-codes them.
///
/// Final values (merge 5.01c), checked against daylight hours (06:00–18:00) of the two published
/// files as regenerated on 2027-01-02: 35 days (Dec 5 – Jan 8), 6 pins, 2,730 pin-hours.
/// All pins: median 3.1 kJ, 25–75% 1.5–5.5 kJ, 90% 9.2 kJ, 8.8% of hours above 10 kJ.
/// Day peaks (210): median 5.2 kJ, 90% 12.9 kJ. Five pins sit on the 0–10 scale almost always
/// (90% of their daylight hours are under 7.1 kJ). Carrillo east is the exception (median 7.0 kJ,
/// day peak above 10 kJ on 20 of 35 days, largest 42.5 kJ) and is carried by the clamp and the
/// "▲ NN kJ" cap, as the spec intends. The glow stops 2 / 4 / 6 split the daylight hours
/// 33% / 29% / 15% / 22%. So the spec's provisional values are kept: 10 / 1–8 / [2, 4, 6] / 10.
public enum UILogicKjScale {
    /// Fixed upper bound of the Day energy axis and the Week right-side energy axis.
    public static let scaleMax: Double = 10
    public static let legendMin: Double = 1
    public static let legendMax: Double = 8
    /// Ascending boundaries between the four sequential glow colors.
    public static let glowStops: [Double] = [2, 4, 6]
    public static let historySparklineMax: Double = 10
    /// "Peak" always means daylight hours, 06:00–18:00 local: clock hours 6 through 18.
    public static let daylightPeakHours: ClosedRange<Int> = 6...18

    // MARK: Day axis ticks (derived from `scaleMax`; nothing else hard-codes a step or a count)

    /// Most intervals a kJ axis may have (6 ticks). The SE energy plot (84 pt) has no room for
    /// more 11 pt labels.
    public static let maxTickIntervals = 5

    /// "Nice" step for a 0…`top` axis: the smallest of 1, 2, 2.5, 3, 4, 5, 10, 20, 25, 50 that
    /// divides `top` evenly into at most `maxTickIntervals` intervals, so the top tick is always
    /// `top` itself. 10 → 2 (0/2/…/10), 8 → 2, 12 → 3, 15 → 3, 6 → 2. Otherwise `top / 4`.
    public static func tickStep(for top: Double) -> Double {
        guard top > 0, top.isFinite else { return 1 }
        for step in [1, 2, 2.5, 3, 4, 5, 10, 20, 25, 50] as [Double] {
            let intervals = (top / step).rounded()
            guard intervals >= 1, intervals <= Double(maxTickIntervals) else { continue }
            if abs(intervals * step - top) < 1e-9 { return step }
        }
        return top / 4
    }

    /// Day axis tick step from the token: 2 while `scaleMax` is 10.
    public static var dayTickStep: Double { tickStep(for: scaleMax) }

    /// Day axis ticks bottom to top, 0 … `scaleMax` (the last one is exactly `scaleMax`).
    public static var dayTicks: [Double] {
        let step = dayTickStep
        let count = max(1, Int((scaleMax / step).rounded()))
        return (0...count).map { $0 == count ? scaleMax : Double($0) * step }
    }

    /// Tick labels bottom to top; only the top tick carries the unit: ["0","2",…,"10 kJ"].
    public static var dayTickLabels: [String] {
        let ticks = dayTicks
        return ticks.enumerated().map { index, value in
            index == ticks.count - 1 ? tickLabel(value) : number(value)
        }
    }

    /// Week right axis top tick, "10 kJ".
    public static var weekTopTickLabel: String { tickLabel(scaleMax) }
    public static var historyTopTickLabel: String { tickLabel(historySparklineMax) }

    /// A token number as written on screen: whole when whole ("10"), else one decimal ("7.5").
    /// Tokens are never truncated (a 7.5 top must not read "7").
    public static func number(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    /// "10 kJ"
    public static func tickLabel(_ value: Double) -> String { "\(number(value)) kJ" }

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
    /// "▲ 31 kJ" (true value). nil when everything fits. Whole kJ when that still reads above the
    /// top; one decimal when rounding would make it look on-scale (8.4 over an 8 top → "▲ 8.4 kJ").
    public static func capLabel(peak: Double?, top: Double = scaleMax) -> String? {
        guard let peak, peak > top else { return nil }
        if peak.rounded() > top { return "▲ \(UILogicUnits.kjWhole(peak))" }
        return "▲ \(UILogicUnits.kj(peak))"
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
        "\(number(legendMin)) … \(number(legendMax))+ kJ · ▲ dump · --- reef est."
    }

    /// Week map legend: "7d day peak 1 … 8+ kJ · ▲ dump day · --- reef est."
    public static var weekLegend: String {
        "7d day peak \(number(legendMin)) … \(number(legendMax))+ kJ · ▲ dump day · --- reef est."
    }

    /// "Wave energy, 1 to 8 or more kilojoules"
    public static var spokenLegend: String {
        "Wave energy, \(number(legendMin)) to \(number(legendMax)) or more kilojoules"
    }

    /// "wave energy, 0 to 10 kilojoules" (axis summary for VoiceOver).
    public static var spokenAxis: String {
        "wave energy, 0 to \(number(scaleMax)) kilojoules"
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
