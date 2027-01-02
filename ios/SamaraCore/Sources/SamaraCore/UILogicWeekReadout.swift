import Foundation

/// Build 5 Week screen strings, scales and readout-pill placement (Job B, spec sections 3, 4, 10).
/// Every visible and spoken value carries its unit; a missing value reads "—" while the other
/// values keep theirs. UI-only; no model or contract code.
public enum UILogicWeekReadout {
    // MARK: Scales

    // The Week right-hand kJ axis is FIXED: UILogicKjScale.scaleMax, clamp + `▲ 31 kJ` cap
    // (UILogicKjScale.capHour / capLabel). No kJ constants here.

    /// Week Waves left break-distance axis top; raised for all rows in 50 ft steps when a bar
    /// is longer.
    public static let feetAxisBase: Double = 100
    public static let feetAxisStep: Double = 50
    /// Week Rain · UV right axis top; raised to the next whole index when UV is higher.
    public static let uvAxisBase: Double = 11
    /// Week Heat ticks (°C) and the drawn domain around them.
    public static let heatTickLow: Double = 24
    public static let heatTickHigh: Double = 32
    public static let heatDomainLow: Double = 22
    public static let heatDomainHigh: Double = 34
    /// WBGT band edges, sun WBGT °C: the existing shipped effort bands (<25.7, <27.9, <30.1,
    /// ≥30.1; see HeatScale). UILogicDayPlot defines the same constants; this is a deliberate
    /// copy so the Week does not depend on the Day file.
    public static let wbgtBandEdges: [Double] = [25.7, 27.9, 30.1]

    /// 100 ft unless a bar is longer, then the next 50 ft.
    public static func feetAxisTop(maxFeet: Double?) -> Double {
        guard let maxFeet, maxFeet > feetAxisBase else { return feetAxisBase }
        return (maxFeet / feetAxisStep).rounded(.up) * feetAxisStep
    }

    /// 11 unless UV is higher, then the next whole index.
    public static func uvAxisTop(maxUV: Double?) -> Double {
        guard let maxUV, maxUV > uvAxisBase else { return uvAxisBase }
        return maxUV.rounded(.up)
    }

    /// Top of the drawn Heat domain: 34 °C unless a value is higher.
    public static func heatDomainTop(maxC: Double?) -> Double {
        guard let maxC, maxC > heatDomainHigh else { return heatDomainHigh }
        return maxC.rounded(.up)
    }

    /// 0…3 index into the WBGT band colors.
    public static func wbgtBand(_ sunC: Double) -> Int {
        var band = 0
        for edge in wbgtBandEdges where sunC >= edge { band += 1 }
        return band
    }

    // MARK: Axis tick strings (the top tick carries the unit)

    public static let bottomTick = "0"

    /// "100 ft"
    public static func feetTopTick(_ top: Double) -> String { UILogicUnits.feet(top) }
    /// "100%"
    public static let percentTopTick = "100%"
    /// "UV 11"
    public static func uvTopTick(_ top: Double) -> String { UILogicUnits.uv(top) }
    /// "32°C", "24°C"
    public static func heatTick(_ value: Double) -> String { UILogicUnits.degreesCTick(value) }

    /// "Clouds · Rain (%) & UV (0–11)"
    public static func rainHeader(uvTop: Double) -> String {
        "Clouds · Rain (%) & UV (0–\(Int(uvTop.rounded())))"
    }

    public static let heatHeader = "WBGT Sun / Shade (°C) · Cool windows"
    public static let sunsetKey = "┆ sunset"

    // MARK: Readout pills

    public enum Variant: Equatable, CaseIterable {
        /// "3.9 kJ · 32 ft · ▲ dump"
        case normal
        /// Separators removed: "3.9 kJ 32 ft ▲ dump"
        case tight
        /// One value per line (accessibility layout only): wraps instead of narrowing further.
        case stacked
    }

    public struct Readout: Equatable {
        public var parts: [String]
        public var separator: String
        /// The touched Waves pill draws red text when the block dumps.
        public var isDump: Bool

        public init(parts: [String], separator: String, isDump: Bool = false) {
            self.parts = parts
            self.separator = separator
            self.isDump = isDump
        }

        public func text(_ variant: Variant) -> String {
            switch variant {
            case .normal: return parts.joined(separator: separator)
            case .tight: return parts.joined(separator: " ")
            case .stacked: return parts.joined(separator: "\n")
            }
        }
    }

    /// Breaker word on the touched pill: `spill`, `plunge`, `▲ dump`. `raw` is the breaker's
    /// identifier ("spilling", "plunging", "shoreDump" / "shore_dump").
    public static func breakerWord(_ raw: String?) -> String? {
        switch raw {
        case "spilling": return "spill"
        case "plunging": return "plunge"
        case "shoreDump", "shore_dump": return "▲ dump"
        case "surging": return "surging"
        case "flat": return "flat"
        default: return nil
        }
    }

    public static func breakerSpoken(_ raw: String?) -> String? {
        switch raw {
        case "spilling": return "spilling"
        case "plunging": return "plunging"
        case "shoreDump", "shore_dump": return "shore dump"
        case "surging": return "surging"
        case "flat": return "flat, no breaking waves"
        default: return nil
        }
    }

    static func isDumpRaw(_ raw: String?) -> Bool { raw == "shoreDump" || raw == "shore_dump" }

    /// Touched: "3.9 kJ · 32 ft · ▲ dump". Other rows: "3.7 kJ · 40 ft".
    public static func waves(kj: Double?, feet: Double?, breaker: String?, touched: Bool) -> Readout {
        var parts = [
            kj.map(UILogicUnits.kj) ?? UILogicUnits.missing,
            feet.map(UILogicUnits.feet) ?? UILogicUnits.missing,
        ]
        if touched { parts.append(breakerWord(breaker) ?? UILogicUnits.missing) }
        return Readout(parts: parts, separator: " · ", isDump: touched && isDumpRaw(breaker))
    }

    /// "28.6°C / 25.7°C" sun / shade (touched and other rows alike).
    public static func heat(sun: Double?, shade: Double?) -> Readout {
        Readout(
            parts: [
                sun.map(UILogicUnits.degreesC) ?? UILogicUnits.missing,
                shade.map(UILogicUnits.degreesC) ?? UILogicUnits.missing,
            ],
            separator: " / "
        )
    }

    /// "38% · 8% · UV 3" cloud / rain chance / UV (touched and other rows alike).
    public static func rainUV(cloud: Double?, rain: Double?, uv: Double?) -> Readout {
        Readout(
            parts: [
                cloud.map(UILogicUnits.percent) ?? UILogicUnits.missing,
                rain.map(UILogicUnits.percent) ?? UILogicUnits.missing,
                uv.map(UILogicUnits.uv) ?? "UV \(UILogicUnits.missing)",
            ],
            separator: " · "
        )
    }

    // MARK: Pill placement (spec section 4, "SE and edge fallback")

    public enum Side: Equatable { case left, right }

    public struct Placement: Equatable {
        public var side: Side
        public var variant: Variant
        /// Leading x of the pill, in the same coordinates as the hairline.
        public var originX: Double
        /// False when no variant fit beside the hairline and the pill was clamped into the plot
        /// (it then overlaps the hairline rather than losing a unit or a digit).
        public var fits: Bool

        public init(side: Side, variant: Variant, originX: Double, fits: Bool) {
            self.side = side
            self.variant = variant
            self.originX = originX
            self.fits = fits
        }
    }

    /// Gap between the hairline and the pill (pt).
    public static let pillGap: Double = 6

    /// Keep the middle-dot format whenever it fits; flip side first; then drop only the
    /// separators; then (accessibility layout, `stackedWidth` given) wrap onto more lines.
    /// Widths are the measured pill widths (text plus padding) of each variant.
    public static func placePill(
        hairlineX: Double,
        normalWidth: Double,
        tightWidth: Double,
        stackedWidth: Double? = nil,
        plotLeft: Double,
        plotRight: Double,
        gap: Double = pillGap,
        preferred: Side = .left
    ) -> Placement {
        var candidates: [(Variant, Double)] = [(.normal, normalWidth), (.tight, tightWidth)]
        if let stackedWidth { candidates.append((.stacked, stackedWidth)) }
        let sides: [Side] = preferred == .left ? [.left, .right] : [.right, .left]
        for (variant, width) in candidates {
            for side in sides {
                let origin = side == .left ? hairlineX - gap - width : hairlineX + gap
                if origin >= plotLeft - 0.001 && origin + width <= plotRight + 0.001 {
                    return Placement(side: side, variant: variant, originX: origin, fits: true)
                }
            }
        }
        // Nothing fits beside the hairline: narrowest variant on the roomier side, clamped.
        let last = candidates[candidates.count - 1]
        let width = last.1
        let roomLeft = hairlineX - plotLeft
        let roomRight = plotRight - hairlineX
        let side: Side = roomLeft >= roomRight ? .left : .right
        var origin = side == .left ? hairlineX - gap - width : hairlineX + gap
        origin = min(origin, plotRight - width)
        origin = max(origin, plotLeft)
        return Placement(side: side, variant: last.0, originX: origin, fits: false)
    }

    /// Time chip center: on the hairline, kept `inset` pt from the screen edges.
    public static func chipCenterX(hairlineX: Double, totalWidth: Double, inset: Double = 30) -> Double {
        guard totalWidth > inset * 2 else { return totalWidth / 2 }
        return min(max(hairlineX, inset), totalWidth - inset)
    }

    // MARK: Row left-column strings

    /// "7–14 kJ", or "—".
    public static func kjRangeText(min: Double?, max: Double?) -> String {
        guard let min, let max else { return UILogicUnits.missing }
        return UILogicUnits.kjRange(min: min, max: max)
    }

    /// "▲ 4h" only when the day dumps; nil (nothing drawn) at 0.
    public static func dumpBadge(hours: Int) -> String? {
        hours > 0 ? "▲ \(hours)h" : nil
    }

    /// "38% · 8%"
    public static func cloudRainText(cloud: Double?, rain: Double?) -> String {
        let c = cloud.map(UILogicUnits.percent) ?? UILogicUnits.missing
        let r = rain.map(UILogicUnits.percent) ?? UILogicUnits.missing
        return "\(c) · \(r)"
    }

    // MARK: Daily summaries (accessibility value when no scrub is active)

    /// "7–14 kJ, ▲ 4h" (daylight min – day peak; the 50 pt left column has no room for "day peak")
    public static func wavesDailyText(minKj: Double?, peakKj: Double?, dumpHours: Int) -> String {
        let range = kjRangeText(min: minKj, max: peakKj)
        guard let badge = dumpBadge(hours: dumpHours) else { return range }
        return "\(range), \(badge)"
    }

    /// "daylight range 7 to 14 kilojoules, shore dump 4 hours". min / peak are daylight values
    /// (06:00–18:00, spec Rev 2), hence "daylight range".
    public static func wavesDailySpoken(minKj: Double?, peakKj: Double?, dumpHours: Int) -> String {
        var text: String
        if let minKj, let peakKj {
            text = "daylight range \(Int(minKj.rounded())) to \(Int(peakKj.rounded())) kilojoules"
        } else {
            text = "wave energy not available"
        }
        if dumpHours > 0 { text += ", shore dump \(dumpHours) \(dumpHours == 1 ? "hour" : "hours")" }
        return text
    }

    /// "31.6°C, 6:15–8:30a"
    public static func heatDailyText(peakSun: Double?, coolStart: Double?, coolEnd: Double?) -> String {
        let peak = peakSun.map(UILogicUnits.degreesC) ?? UILogicUnits.missing
        guard let coolStart, let coolEnd else { return peak }
        return "\(peak), \(UILogicUnits.clockRange(startHour: coolStart, endHour: coolEnd))"
    }

    /// "peak WBGT 31.6 degrees Celsius in sun, cool window 6:15 to 8:30 AM"
    public static func heatDailySpoken(peakSun: Double?, coolStart: Double?, coolEnd: Double?) -> String {
        var text = peakSun.map { "peak WBGT \(UILogicUnits.spokenDegreesC($0)) in sun" } ?? "WBGT not available"
        if let coolStart, let coolEnd {
            text += ", cool window \(UILogicUnits.spokenClock(fractionalHour: coolStart)) to "
                + UILogicUnits.spokenClock(fractionalHour: coolEnd)
        }
        return text
    }

    /// "38% · 8%, UV 10"
    public static func rainDailyText(peakCloud: Double?, peakRain: Double?, peakUV: Double?) -> String {
        let uv = peakUV.map(UILogicUnits.uv) ?? "UV \(UILogicUnits.missing)"
        return "\(cloudRainText(cloud: peakCloud, rain: peakRain)), \(uv)"
    }

    /// "peak clouds 38 percent, peak rain 8 percent, peak UV index 10"
    public static func rainDailySpoken(peakCloud: Double?, peakRain: Double?, peakUV: Double?) -> String {
        let cloud = peakCloud.map { "peak clouds \(UILogicUnits.spokenPercent($0))" } ?? "clouds not available"
        let rain = peakRain.map { "peak rain \(UILogicUnits.spokenPercent($0))" } ?? "rain not available"
        let uv = peakUV.map { "peak \(UILogicUnits.spokenUV($0))" } ?? "UV index not available"
        return "\(cloud), \(rain), \(uv)"
    }

    // MARK: VoiceOver (spec section 10)

    /// "Saturday January 2 at 4 PM, 3.9 kilojoules, breaks 32 feet out, shore dump"
    public static func spokenWaves(day: String, hour: Int, kj: Double?, feet: Double?, breaker: String?) -> String {
        var text = "\(day) at \(UILogicUnits.spokenHour(hour)), "
        text += kj.map(UILogicUnits.spokenKj) ?? "wave energy not available"
        text += ", "
        text += feet.map { "breaks \(UILogicUnits.spokenFeet($0)) out" } ?? "break distance not available"
        if let word = breakerSpoken(breaker) { text += ", \(word)" }
        return text
    }

    /// "Saturday January 2 at 4 PM, WBGT 28.6 degrees Celsius in sun, 25.7 degrees Celsius in shade"
    public static func spokenHeat(day: String, hour: Int, sun: Double?, shade: Double?) -> String {
        let sunText = sun.map { "\(UILogicUnits.spokenDegreesC($0)) in sun" } ?? "sun not available"
        let shadeText = shade.map { "\(UILogicUnits.spokenDegreesC($0)) in shade" } ?? "shade not available"
        return "\(day) at \(UILogicUnits.spokenHour(hour)), WBGT \(sunText), \(shadeText)"
    }

    /// "Saturday January 2 at 4 PM, clouds 38 percent, rain 8 percent, UV index 3"
    public static func spokenRainUV(day: String, hour: Int, cloud: Double?, rain: Double?, uv: Double?) -> String {
        let cloudText = cloud.map { "clouds \(UILogicUnits.spokenPercent($0))" } ?? "clouds not available"
        let rainText = rain.map { "rain \(UILogicUnits.spokenPercent($0))" } ?? "rain not available"
        let uvText = uv.map(UILogicUnits.spokenUV) ?? "UV index not available"
        return "\(day) at \(UILogicUnits.spokenHour(hour)), \(cloudText), \(rainText), \(uvText)"
    }

    private static func trimmed(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    /// "Left axis, break distance, 0 to 100 feet. Right axis, wave energy, 0 to 10 kilojoules."
    public static func wavesAxisSummary(feetTop: Double) -> String {
        "Left axis, break distance, 0 to \(Int(feetTop.rounded())) feet. Right axis, \(UILogicKjScale.spokenAxis)."
    }

    /// "Left axis, WBGT, 24 to 32 degrees Celsius."
    public static func heatAxisSummary(low: Double = heatTickLow, high: Double = heatTickHigh) -> String {
        "Left axis, WBGT, \(trimmed(low)) to \(trimmed(high)) degrees Celsius."
    }

    /// "Left axis, clouds and rain chance, 0 to 100 percent. Right axis, UV index, 0 to 11."
    public static func rainAxisSummary(uvTop: Double) -> String {
        "Left axis, clouds and rain chance, 0 to 100 percent. Right axis, UV index, 0 to \(Int(uvTop.rounded()))."
    }

    /// Row label: the spoken sentence, then the axis summary.
    public static func rowLabel(sentence: String, axisSummary: String) -> String {
        "\(sentence). \(axisSummary)"
    }
}
