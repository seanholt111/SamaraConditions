import Foundation

/// Build 5 UI logic (Job B, loop 5.01b). Pure string formatting so every axis tick and
/// every readout states its unit (rule of Jan 2 2027: no unitless tick or readout strings).
/// This file is UI-only and does not touch the wave model or the data contract.
public enum UILogicUnits {
    // MARK: Visible strings

    /// "7.8 kJ"
    public static func kj(_ value: Double) -> String {
        String(format: "%.1f kJ", value)
    }

    /// "8 kJ" (History cells, axis ticks, map legend).
    public static func kjWhole(_ value: Double) -> String {
        "\(Int(value.rounded())) kJ"
    }

    /// "7–14 kJ" daily min–max. The unit is written once, after the range.
    public static func kjRange(min: Double, max: Double) -> String {
        "\(Int(min.rounded()))–\(Int(max.rounded())) kJ"
    }

    /// "32 ft" break distance.
    public static func feet(_ value: Double) -> String {
        "\(Int(value.rounded())) ft"
    }

    /// Range whisker label (spec Rev 1): "22–44 ft".
    public static func feetRange(low: Double, high: Double) -> String {
        "\(Int(low.rounded()))–\(Int(high.rounded())) ft"
    }

    /// "22 to 44 feet"
    public static func spokenFeetRange(low: Double, high: Double) -> String {
        "\(Int(low.rounded())) to \(Int(high.rounded())) feet"
    }

    /// Value placeholder when a field is missing (spec Rev 1: a missing value reads "—").
    public static let missing = "—"

    /// "1.6 ft" tide height.
    public static func tideFeet(_ value: Double) -> String {
        String(format: "%.1f ft", value)
    }

    /// "38%"
    public static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    /// "UV 3"
    public static func uv(_ value: Double) -> String {
        "UV \(Int(value.rounded()))"
    }

    /// "28.6°C"
    public static func degreesC(_ value: Double) -> String {
        String(format: "%.1f°C", value)
    }

    /// "32°C" axis tick.
    public static func degreesCTick(_ value: Double) -> String {
        "\(Int(value.rounded()))°C"
    }

    /// "0.4 mm"
    public static func millimetres(_ value: Double) -> String {
        String(format: "%.1f mm", value)
    }

    /// Week Waves / Day readout: "7.4 kJ · 40 ft".
    public static func kjAndFeet(kj: Double, feet: Double) -> String {
        "\(self.kj(kj)) · \(self.feet(feet))"
    }

    /// "28.6°C / 25.7°C" sun / shade.
    public static func sunShade(sun: Double, shade: Double) -> String {
        "\(degreesC(sun)) / \(degreesC(shade))"
    }

    /// "38% · 8% · UV 3" clouds, rain chance, UV.
    public static func cloudRainUV(cloud: Double, rain: Double, uv: Double) -> String {
        "\(percent(cloud)) · \(percent(rain)) · \(self.uv(uv))"
    }

    /// Day wind pill (spec Rev 1): "from NE · 14 km/h · gust 24 km/h"
    public static func wind(fromDeg: Double, kmh: Double, gustKmh: Double?) -> String {
        let speed = Int(kmh.rounded())
        if let gustKmh {
            return "from \(compass(fromDeg)) · \(speed) km/h · gust \(Int(gustKmh.rounded())) km/h"
        }
        return "from \(compass(fromDeg)) · \(speed) km/h"
    }

    /// Week: "from NE · 12–22 km/h"
    public static func windRange(fromDeg: Double, minKmh: Double, maxKmh: Double) -> String {
        "from \(compass(fromDeg)) · \(Int(minKmh.rounded()))–\(Int(maxKmh.rounded())) km/h"
    }

    // MARK: Compass

    private static let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
    private static let spokenPoints = [
        "north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest",
    ]

    private static func octant(_ degrees: Double) -> Int {
        let wrapped = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return Int((wrapped / 45).rounded()) % 8
    }

    /// 8-point compass name of the direction the wind comes FROM.
    public static func compass(_ degrees: Double) -> String { points[octant(degrees)] }

    public static func compassSpoken(_ degrees: Double) -> String { spokenPoints[octant(degrees)] }

    /// Flow convention: the arrow points where the wind blows TOWARD, as a screen rotation in
    /// degrees clockwise from "up" (north). Wind from NE (45°) blows toward SW (225°).
    public static func windArrowRotation(fromDeg: Double) -> Double {
        ((fromDeg + 180).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
    }

    // MARK: Clock (Costa Rica wall clock, hours counted from local midnight)

    /// Time chip: "4:00p", "12:00a". Never prefixed.
    public static func chipClock(hour: Int) -> String {
        let wrapped = ((hour % 24) + 24) % 24
        let hour12 = wrapped % 12 == 0 ? 12 : wrapped % 12
        return "\(hour12):00\(wrapped < 12 ? "a" : "p")"
    }

    /// Fractional hour of day to "3:27p".
    public static func clock(fractionalHour: Double) -> String {
        var minutes = Int((fractionalHour * 60).rounded())
        minutes = ((minutes % 1440) + 1440) % 1440
        let hour = minutes / 60
        let minute = minutes % 60
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d%@", hour12, minute, hour < 12 ? "a" : "p")
    }

    /// Time-axis tick: "12a", "3p".
    public static func axisClock(hour: Int) -> String {
        let wrapped = ((hour % 24) + 24) % 24
        let hour12 = wrapped % 12 == 0 ? 12 : wrapped % 12
        return "\(hour12)\(wrapped < 12 ? "a" : "p")"
    }

    /// "6:15–8:30a", "11:30a–1:00p". Suffix is written once when both ends share it.
    public static func clockRange(startHour: Double, endHour: Double) -> String {
        let start = clock(fractionalHour: startHour)
        let end = clock(fractionalHour: endHour)
        if start.last == end.last {
            return "\(start.dropLast())–\(end)"
        }
        return "\(start)–\(end)"
    }

    // MARK: VoiceOver (units spoken in full)

    /// "4 PM", "noon", "midnight".
    public static func spokenHour(_ hour: Int) -> String {
        let wrapped = ((hour % 24) + 24) % 24
        if wrapped == 0 { return "midnight" }
        if wrapped == 12 { return "noon" }
        return "\(wrapped % 12) \(wrapped < 12 ? "AM" : "PM")"
    }

    /// "3:27 PM"
    public static func spokenClock(fractionalHour: Double) -> String {
        var minutes = Int((fractionalHour * 60).rounded())
        minutes = ((minutes % 1440) + 1440) % 1440
        let hour = minutes / 60
        let minute = minutes % 60
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        let suffix = hour < 12 ? "AM" : "PM"
        if minute == 0 { return "\(hour12) \(suffix)" }
        return String(format: "%d:%02d %@", hour12, minute, suffix)
    }

    private static func trimmed(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    /// "7.4 kilojoules"
    public static func spokenKj(_ value: Double) -> String { "\(trimmed(value)) kilojoules" }

    /// "40 feet"
    public static func spokenFeet(_ value: Double) -> String {
        let whole = Int(value.rounded())
        return whole == 1 ? "1 foot" : "\(whole) feet"
    }

    /// "1.6 feet"
    public static func spokenTideFeet(_ value: Double) -> String { "\(trimmed(value)) feet" }

    /// "38 percent"
    public static func spokenPercent(_ value: Double) -> String { "\(Int(value.rounded())) percent" }

    /// "UV index 3"
    public static func spokenUV(_ value: Double) -> String { "UV index \(Int(value.rounded()))" }

    /// "28.6 degrees Celsius"
    public static func spokenDegreesC(_ value: Double) -> String { "\(trimmed(value)) degrees Celsius" }

    /// "7.4 kilojoules, 40 feet"
    public static func spokenKjAndFeet(kj: Double, feet: Double) -> String {
        "\(spokenKj(kj)), \(spokenFeet(feet))"
    }

    /// "Wind from northeast, 14 kilometers per hour, gusts to 24 kilometers per hour" (Rev 1:
    /// every spoken number carries its unit, the gust included)
    public static func spokenWind(fromDeg: Double, kmh: Double, gustKmh: Double?) -> String {
        var text = "Wind from \(compassSpoken(fromDeg)), \(Int(kmh.rounded())) kilometers per hour"
        if let gustKmh { text += ", gusts to \(Int(gustKmh.rounded())) kilometers per hour" }
        return text
    }
}
