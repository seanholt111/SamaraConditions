import Foundation

/// Build 5 Day plot stack logic (Job B, loop 5.01b): shared x geometry, axis ranges and tick
/// labels (every top tick carries its unit), the H/L pill dodge rule, the range-whisker label
/// placement and the visible / spoken readouts. Pure Foundation, no drawing types; the
/// SwiftUI side (DayPlots.swift) converts to CGFloat at the edge.
public enum UILogicDayPlot {
    // MARK: - Shared x geometry

    /// Vertical insets inside every plot canvas (pt): the top tick sits `plotInsetTop` below the
    /// canvas top, the zero line `plotInsetBottom` above the canvas bottom.
    public static let plotInsetTop: Double = 8
    public static let plotInsetBottom: Double = 7

    /// Width of the plotted area between the two gutters.
    public static func plotWidth(totalWidth: Double, padL: Double, padR: Double) -> Double {
        max(0, totalWidth - padL - padR)
    }

    /// Width of one hour slot.
    public static func slotWidth(totalWidth: Double, padL: Double, padR: Double) -> Double {
        plotWidth(totalWidth: totalWidth, padL: padL, padR: padR) / 24
    }

    /// x of a fractional clock hour, 0…24 mapped linearly onto padL…(width − padR).
    public static func x(hour: Double, totalWidth: Double, padL: Double, padR: Double) -> Double {
        padL + hour / 24 * plotWidth(totalWidth: totalWidth, padL: padL, padR: padR)
    }

    /// x of the centre of hour slot `hour` (slot 16 = 16:00–17:00, centred at 16.5). Bars, the
    /// scrub hairline and the scrub dots sit here.
    public static func slotCenterX(hour: Int, totalWidth: Double, padL: Double, padR: Double) -> Double {
        x(hour: Double(hour) + 0.5, totalWidth: totalWidth, padL: padL, padR: padR)
    }

    /// Hour slot under x, clamped to 0…23 (touches in the gutters snap to the first / last hour).
    public static func hour(x: Double, totalWidth: Double, padL: Double, padR: Double) -> Int {
        let width = plotWidth(totalWidth: totalWidth, padL: padL, padR: padR)
        guard width > 0, x.isFinite else { return 0 }
        let raw = ((x - padL) / width * 24).rounded(.down)
        if raw < 0 { return 0 }
        if raw > 23 { return 23 }
        return Int(raw)
    }

    /// y of a value inside a canvas of `height`, between the insets, clamped to the range.
    public static func y(value: Double, lower: Double, upper: Double, height: Double) -> Double {
        let bottom = height - plotInsetBottom
        let span = max(0, bottom - plotInsetTop)
        guard upper > lower else { return bottom }
        let t = min(max((value - lower) / (upper - lower), 0), 1)
        return bottom - t * span
    }

    /// Time chip centre: on the scrub x, kept `edge` pt from both screen edges.
    public static func chipCenterX(scrubX: Double, totalWidth: Double, edge: Double = 30) -> Double {
        guard totalWidth > edge * 2 else { return totalWidth / 2 }
        return min(max(scrubX, edge), totalWidth - edge)
    }

    /// Hour after one VoiceOver adjustable step, clamped to 0…23.
    public static func steppedHour(_ hour: Int, by delta: Int) -> Int {
        min(max(hour + delta, 0), 23)
    }

    // MARK: - WBGT bands

    /// Sun-WBGT band edges (°C) for the WBGT column colors. These are the existing effort bands
    /// already in the shipped app (`HeatScale.minutes`: under 25.7, under 27.9, under 30.1,
    /// 30.1 and over). Not new thresholds; drawing bands only.
    public static let wbgtBandEdge1: Double = 25.7
    public static let wbgtBandEdge2: Double = 27.9
    public static let wbgtBandEdge3: Double = 30.1

    /// Band index 0…3 for a sun WBGT value (index into `Palette.wbgt`).
    public static func wbgtBandIndex(sunC: Double) -> Int {
        if sunC < wbgtBandEdge1 { return 0 }
        if sunC < wbgtBandEdge2 { return 1 }
        if sunC < wbgtBandEdge3 { return 2 }
        return 3
    }

    // MARK: - Axes

    /// What the top tick of an axis says after its number.
    public enum TickUnit: Equatable {
        case percent, uvIndex, celsius, kilojoules, feet
    }

    public struct Axis: Equatable {
        /// Value drawn at the bottom inset.
        public let lower: Double
        /// Value drawn at the top inset.
        public let upper: Double
        /// Tick values, bottom to top.
        public let ticks: [Double]
        /// Tick strings, bottom to top; only the top one carries the unit.
        public let labels: [String]

        public init(lower: Double, upper: Double, ticks: [Double], labels: [String]) {
            self.lower = lower
            self.upper = upper
            self.ticks = ticks
            self.labels = labels
        }

        /// Highest tick value (the one with the unit).
        public var topTick: Double { ticks.last ?? upper }
        public var bottomTick: Double { ticks.first ?? lower }
    }

    /// Axis top extension (Rev 1: "if an axis range changes dynamically, attach the same unit to
    /// its new highest tick"): `baseTop` unless the data goes above it, then the next multiple
    /// of `step` at or above the data.
    public static func axisTop(dataMax: Double?, baseTop: Double, step: Double) -> Double {
        guard let dataMax, dataMax.isFinite, step > 0, dataMax > baseTop else { return baseTop }
        return (dataMax / step).rounded(.up) * step
    }

    /// Mirror of `axisTop` for the low end.
    public static func axisBottom(dataMin: Double?, baseBottom: Double, step: Double) -> Double {
        guard let dataMin, dataMin.isFinite, step > 0, dataMin < baseBottom else { return baseBottom }
        return (dataMin / step).rounded(.down) * step
    }

    /// from, from + step, … up to and including `to` (within a small tolerance).
    public static func tickValues(from: Double, to: Double, step: Double) -> [Double] {
        guard step > 0, to >= from else { return [from] }
        var values: [Double] = []
        var value = from
        while value <= to + step * 0.001 {
            values.append(value)
            value += step
            if values.count > 64 { break }
        }
        return values
    }

    /// Bare numbers, except the top tick which carries the unit: `0`, `50`, `100%`;
    /// `0`, `6`, `UV 11`; `24`, `28`, `32°C`; `0`, `2`, … `10 kJ`; `0`, `50`, `100`, `150 ft`.
    public static func tickLabels(_ values: [Double], unit: TickUnit) -> [String] {
        values.enumerated().map { index, value in
            guard index == values.count - 1 else { return "\(Int(value.rounded()))" }
            switch unit {
            case .percent: return UILogicUnits.percent(value)
            case .uvIndex: return UILogicUnits.uv(value)
            case .celsius: return UILogicUnits.degreesCTick(value)
            case .kilojoules: return UILogicUnits.kjWhole(value)
            case .feet: return UILogicUnits.feet(value)
            }
        }
    }

    /// Plot 1 left axis: `0`, `50`, `100%`.
    public static func cloudAxis() -> Axis {
        let ticks: [Double] = [0, 50, 100]
        return Axis(lower: 0, upper: 100, ticks: ticks, labels: tickLabels(ticks, unit: .percent))
    }

    /// Plot 1 right axis: `0`, `6`, `UV 11` (top extends to the whole UV above 11).
    public static func uvAxis(dataMax: Double?) -> Axis {
        let top = axisTop(dataMax: dataMax, baseTop: 11, step: 1)
        let ticks: [Double] = [0, 6, top]
        return Axis(lower: 0, upper: top, ticks: ticks, labels: tickLabels(ticks, unit: .uvIndex))
    }

    /// Plot 2 left axis: 22…34 °C with ticks `24`, `28`, `32°C`. If the data goes outside,
    /// the range grows in 4 °C steps (2 °C margin past the outer tick) and the unit moves to
    /// the new top tick.
    public static func wbgtAxis(dataMin: Double?, dataMax: Double?) -> Axis {
        var topTick: Double = 32
        if let dataMax, dataMax.isFinite, dataMax > 34 {
            topTick = max(32, ((dataMax - 2) / 4).rounded(.up) * 4)
        }
        var bottomTick: Double = 24
        if let dataMin, dataMin.isFinite, dataMin < 22 {
            bottomTick = min(24, ((dataMin + 2) / 4).rounded(.down) * 4)
        }
        let ticks = tickValues(from: bottomTick, to: topTick, step: 4)
        return Axis(lower: bottomTick - 2, upper: topTick + 2, ticks: ticks, labels: tickLabels(ticks, unit: .celsius))
    }

    /// Plot 3 left axis: FIXED 0…`UILogicKjScale.scaleMax` (Rev 2b, design tokens, never
    /// auto-extending). Ticks and labels come from `UILogicKjScale`; the top one carries " kJ".
    public static func kjAxis() -> Axis {
        Axis(lower: 0, upper: UILogicKjScale.scaleMax,
             ticks: UILogicKjScale.dayTicks, labels: UILogicKjScale.dayTickLabels)
    }

    public struct KjCap: Equatable {
        public let hour: Int
        public let value: Double
        /// "▲ 31 kJ", true value.
        public let label: String
    }

    /// Cap label for hourly kJ above the fixed scale: at the highest such hour, true value
    /// (`UILogicKjScale.capHour` / `capLabel`). nil when every value fits (never silently clip).
    public static func kjCap(hourly: [Double?], scaleMax: Double = UILogicKjScale.scaleMax) -> KjCap? {
        guard let peak = UILogicKjScale.capHour(values: hourly, top: scaleMax),
              let label = UILogicKjScale.capLabel(peak: peak.value, top: scaleMax) else { return nil }
        return KjCap(hour: peak.hour, value: peak.value, label: label)
    }

    /// Plot 4 left axis: `0`, `50`, `100`, `150 ft`, growing in 50 ft steps past 150.
    public static func breakAxis(dataMax: Double?) -> Axis {
        let top = axisTop(dataMax: dataMax, baseTop: 150, step: 50)
        let ticks = tickValues(from: 0, to: top, step: 50)
        return Axis(lower: 0, upper: top, ticks: ticks, labels: tickLabels(ticks, unit: .feet))
    }

    /// Headroom above the top tide tick so H pills fit over the peaks (board: 8 ft of 9.5).
    public static let tideHeadroom: Double = 0.1875

    /// Plot 4 right axis: `0`, `4`, `8 ft`, growing in 4 ft steps past 8. Negative tides lower
    /// the drawn range (whole feet) but the ticks stay at 0 and up.
    public static func tideAxis(dataMin: Double?, dataMax: Double?) -> Axis {
        let top = axisTop(dataMax: dataMax, baseTop: 8, step: 4)
        let ticks = tickValues(from: 0, to: top, step: 4)
        let lower = axisBottom(dataMin: dataMin, baseBottom: 0, step: 1)
        return Axis(lower: lower, upper: top * (1 + tideHeadroom), ticks: ticks, labels: tickLabels(ticks, unit: .feet))
    }

    // MARK: - H/L pill dodge (P1 fix)

    public static let dodgeWindowHours: Double = 1.25
    public static let dodgeRaise: Double = 14
    public static let dodgeFadeOpacity: Double = 0.35

    public enum PillDodge: Equatable {
        case normal
        /// Move the pill up by this many points.
        case raised(by: Double)
        /// Keep the position, draw at this opacity.
        case faded(opacity: Double)

        public var yOffset: Double {
            switch self {
            case .normal, .faded: return 0
            case .raised(let by): return -by
            }
        }

        public var opacity: Double {
            switch self {
            case .normal, .raised: return 1
            case .faded(let opacity): return opacity
            }
        }
    }

    /// When |scrub slot centre − extremum hour| ≤ 1.25 h (or `force`, e.g. the whisker label
    /// overlaps the pill), raise the pill 14 pt; if that would push its top above `plotTop`,
    /// keep it in place and fade it to 35 %.
    public static func pillDodge(
        scrubHourCenter: Double,
        extremumHour: Double,
        pillTopY: Double,
        plotTop: Double,
        force: Bool = false
    ) -> PillDodge {
        let near = abs(scrubHourCenter - extremumHour) <= dodgeWindowHours
        guard near || force else { return .normal }
        if pillTopY - dodgeRaise < plotTop { return .faded(opacity: dodgeFadeOpacity) }
        return .raised(by: dodgeRaise)
    }

    /// Axis-aligned rectangle overlap test (x, y = top-left).
    public static func overlaps(
        x1: Double, y1: Double, w1: Double, h1: Double,
        x2: Double, y2: Double, w2: Double, h2: Double
    ) -> Bool {
        x1 < x2 + w2 && x2 < x1 + w1 && y1 < y2 + h2 && y2 < y1 + h1
    }

    /// Index of the tide mark nearest to `hour`.
    public static func nearestIndex(of hours: [Double], to hour: Double) -> Int? {
        var best: (index: Int, distance: Double)?
        for (index, value) in hours.enumerated() {
            let distance = abs(value - hour)
            if let current = best, current.distance <= distance { continue }
            best = (index, distance)
        }
        return best?.index
    }

    /// Centre x of a pill of `width` over `x`, kept inside minX…maxX.
    public static func clampedCenterX(_ x: Double, width: Double, minX: Double, maxX: Double) -> Double {
        let low = minX + width / 2
        let high = maxX - width / 2
        guard high > low else { return (minX + maxX) / 2 }
        return min(max(x, low), high)
    }

    // MARK: - Range whisker label

    /// Gap between the whisker and its label (pt).
    public static let whiskerLabelGap: Double = 7

    /// Left edge of the whisker label: right of the whisker if it fits before `plotMaxX`,
    /// otherwise left of it; always kept inside plotMinX…plotMaxX.
    public static func whiskerLabelX(whiskerX: Double, labelWidth: Double, plotMinX: Double, plotMaxX: Double) -> Double {
        let right = whiskerX + whiskerLabelGap
        if right + labelWidth <= plotMaxX { return right }
        let left = whiskerX - whiskerLabelGap - labelWidth
        return max(plotMinX, min(left, plotMaxX - labelWidth))
    }

    /// Top edge of the whisker label: beside the whisker's upper end, inside the plot.
    public static func whiskerLabelY(whiskerTopY: Double, labelHeight: Double, plotHeight: Double) -> Double {
        let preferred = whiskerTopY - 2
        let maxY = plotHeight - plotInsetBottom - labelHeight
        return max(1, min(preferred, maxY))
    }

    // MARK: - Visible readouts (header text and accessibilityValue)

    public static func orMissing(_ value: Double?, _ format: (Double) -> String) -> String {
        guard let value, value.isFinite else { return UILogicUnits.missing }
        return format(value)
    }

    /// "UV 3"; "UV —" when missing (the name stays so the value is never unlabeled).
    public static func uvText(_ uv: Double?) -> String {
        guard let uv, uv.isFinite else { return "UV \(UILogicUnits.missing)" }
        return UILogicUnits.uv(uv)
    }

    /// "38% · 8%" (the part before the UV readout).
    public static func cloudRainText(cloudPct: Double?, rainPct: Double?) -> String {
        "\(orMissing(cloudPct, UILogicUnits.percent)) · \(orMissing(rainPct, UILogicUnits.percent))"
    }

    /// "38% · 8% · UV 3"
    public static func cloudsReadout(cloudPct: Double?, rainPct: Double?, uv: Double?) -> String {
        "\(cloudRainText(cloudPct: cloudPct, rainPct: rainPct)) · \(uvText(uv))"
    }

    /// "28.6°C / 25.7°C"
    public static func wbgtReadout(sunC: Double?, shadeC: Double?) -> String {
        "\(orMissing(sunC, UILogicUnits.degreesC)) / \(orMissing(shadeC, UILogicUnits.degreesC))"
    }

    /// "7.8 kJ"
    public static func energyReadout(kj: Double?) -> String {
        orMissing(kj, UILogicUnits.kj)
    }

    /// "32 ft"
    public static func breakFeetText(_ feet: Double?) -> String {
        orMissing(feet, UILogicUnits.feet)
    }

    /// "tide 1.6 ft"; "tide —"
    public static func tideText(_ tideFt: Double?) -> String {
        "tide \(orMissing(tideFt, UILogicUnits.tideFeet))"
    }

    /// "32 ft · dump · tide 1.6 ft". `breakerWord` is spill / plunge / dump, or nil ("—").
    public static func breakReadout(breakFt: Double?, breakerWord: String?, tideFt: Double?) -> String {
        "\(breakFeetText(breakFt)) · \(breakerWord ?? UILogicUnits.missing) · \(tideText(tideFt))"
    }

    /// "22–44 ft", or nil when either end is missing or both are 0 (flat: no whisker).
    public static func whiskerLabel(p10: Double?, p90: Double?) -> String? {
        guard let p10, let p90, p10.isFinite, p90.isFinite else { return nil }
        guard p10 > 0 || p90 > 0 else { return nil }
        return UILogicUnits.feetRange(low: min(p10, p90), high: max(p10, p90))
    }

    /// Break row accessibilityValue: the header readout plus the whisker text when shown.
    public static func breakAccessibilityValue(readout: String, whisker: String?) -> String {
        guard let whisker else { return readout }
        return "\(readout), \(whisker)"
    }

    // MARK: - Spoken summaries (VoiceOver, spec section 10)

    public static let spokenMissing = "not available"

    public struct HourSpan: Equatable {
        public let start: Double
        public let end: Double
        public init(start: Double, end: Double) {
            self.start = start
            self.end = end
        }
    }

    private static func trimmed(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    private static func spokenOrMissing(_ value: Double?, _ format: (Double) -> String) -> String {
        guard let value, value.isFinite else { return spokenMissing }
        return format(value)
    }

    /// "6:15 to 8:30 AM", "11:30 AM to 1 PM": the AM / PM word is said once when shared.
    public static func spokenClockRange(start: Double, end: Double) -> String {
        let first = UILogicUnits.spokenClock(fractionalHour: start)
        let second = UILogicUnits.spokenClock(fractionalHour: end)
        for suffix in [" AM", " PM"] where first.hasSuffix(suffix) && second.hasSuffix(suffix) {
            return "\(first.dropLast(suffix.count)) to \(second)"
        }
        return "\(first) to \(second)"
    }

    /// "a", "a and b", "a, b and c".
    public static func spokenList(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        default:
            return "\(items.dropLast().joined(separator: ", ")) and \(items[items.count - 1])"
        }
    }

    /// "Clouds 38 percent, rain 8 percent, UV index 3 at 4 PM. Peak UV index 10 at noon."
    public static func cloudsSummary(
        cloudPct: Double?, rainPct: Double?, uv: Double?, hour: Int,
        peakUV: Double?, peakUVHour: Int?
    ) -> String {
        let cloud = spokenOrMissing(cloudPct, UILogicUnits.spokenPercent)
        let rain = spokenOrMissing(rainPct, UILogicUnits.spokenPercent)
        let uvWords: String
        if let uv, uv.isFinite { uvWords = UILogicUnits.spokenUV(uv) } else { uvWords = "UV index \(spokenMissing)" }
        var text = "Clouds \(cloud), rain \(rain), \(uvWords) at \(UILogicUnits.spokenHour(hour))."
        if let peakUV, let peakUVHour, peakUV.isFinite {
            text += " Peak \(UILogicUnits.spokenUV(peakUV)) at \(UILogicUnits.spokenHour(peakUVHour))."
        }
        return text
    }

    /// "Left axis, clouds and rain, 0 to 100 percent. Right axis, UV index, 0 to 11."
    public static func cloudsAxisSummary(uvTop: Double) -> String {
        "Left axis, clouds and rain, 0 to 100 percent. Right axis, UV index, 0 to \(Int(uvTop.rounded()))."
    }

    /// "Heat WBGT 28.6 degrees Celsius in sun, 25.7 degrees Celsius in shade at 4 PM.
    ///  Cool windows 6:15 to 8:30 AM and 4:40 to 5 PM."
    public static func heatSummary(sunC: Double?, shadeC: Double?, hour: Int, coolWindows: [HourSpan]) -> String {
        let sun = spokenOrMissing(sunC, UILogicUnits.spokenDegreesC)
        let shade = spokenOrMissing(shadeC, UILogicUnits.spokenDegreesC)
        var text = "Heat WBGT \(sun) in sun, \(shade) in shade at \(UILogicUnits.spokenHour(hour))."
        if coolWindows.isEmpty {
            text += " No cool windows."
        } else {
            let spans = coolWindows.map { spokenClockRange(start: $0.start, end: $0.end) }
            text += " Cool \(coolWindows.count == 1 ? "window" : "windows") \(spokenList(spans))."
        }
        return text
    }

    /// "Left axis, WBGT, 24 to 32 degrees Celsius."
    public static func heatAxisSummary(bottomTick: Double, topTick: Double) -> String {
        "Left axis, WBGT, \(Int(bottomTick.rounded())) to \(Int(topTick.rounded())) degrees Celsius."
    }

    /// "Wave energy at Carrillo east end, 7.8 kilojoules at 4 PM. Daylight range 7.1 to 14.2 kilojoules."
    /// `minKj` / `maxKj` are the DAYLIGHT (06:00–18:00) min and day peak (spec Rev 2), so the
    /// spoken range says "Daylight", not "Daily".
    public static func energySummary(pinName: String, kj: Double?, hour: Int, minKj: Double?, maxKj: Double?) -> String {
        let value = spokenOrMissing(kj, UILogicUnits.spokenKj)
        var text = "Wave energy at \(pinName), \(value) at \(UILogicUnits.spokenHour(hour))."
        if let minKj, let maxKj, minKj.isFinite, maxKj.isFinite {
            text += " Daylight range \(trimmed(minKj)) to \(UILogicUnits.spokenKj(maxKj))."
        }
        return text
    }

    /// "Left axis, wave energy, 0 to 10 kilojoules." (from `UILogicKjScale.spokenAxis`)
    public static func energyAxisSummary() -> String {
        "Left axis, \(UILogicKjScale.spokenAxis)."
    }

    /// "Break distance 32 feet, shore dump, range 22 to 44 feet, tide 1.6 feet at 4 PM. Low tide 3:27 PM."
    /// `breakerSpoken` is spilling / plunging / shore dump; `tideMark` is e.g. "Low tide 3:27 PM".
    public static func breakSummary(
        breakFt: Double?, breakerSpoken: String?, p10: Double?, p90: Double?,
        tideFt: Double?, hour: Int, tideMark: String?
    ) -> String {
        var parts: [String] = ["Break distance \(spokenOrMissing(breakFt, UILogicUnits.spokenFeet))"]
        parts.append(breakerSpoken ?? "breaker type \(spokenMissing)")
        if let p10, let p90, p10.isFinite, p90.isFinite, p10 > 0 || p90 > 0 {
            parts.append("range \(UILogicUnits.spokenFeetRange(low: min(p10, p90), high: max(p10, p90)))")
        }
        parts.append("tide \(spokenOrMissing(tideFt, UILogicUnits.spokenTideFeet))")
        var text = "\(parts.joined(separator: ", ")) at \(UILogicUnits.spokenHour(hour))."
        if let tideMark, !tideMark.isEmpty { text += " \(tideMark)." }
        return text
    }

    /// "Left axis, break distance, 0 to 150 feet. Tide, 0 to 8 feet."
    public static func breakAxisSummary(breakTop: Double, tideTop: Double) -> String {
        "Left axis, break distance, 0 to \(Int(breakTop.rounded())) feet. Tide, 0 to \(Int(tideTop.rounded())) feet."
    }

    /// Spoken line for plots 3 and 4 while the marine feed is down.
    public static let waveFeedUnavailable = "Wave feed unavailable"
}
