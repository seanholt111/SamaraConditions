import Foundation

/// Build 5 comparison map and 6-pin bar logic (Job B, loop 5.01b, spec section 6).
/// Pure geometry and strings in points (Double), so it can be unit tested without SwiftUI.
/// It does not touch the wave model or the data contract.
public enum UILogicMap {
    // MARK: Geometry types

    public struct MapPoint: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public struct MapRect: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var maxX: Double { x + width }
        public var maxY: Double { y + height }

        public func intersects(_ other: MapRect) -> Bool {
            x < other.maxX && other.x < maxX && y < other.maxY && other.y < maxY
        }

        public func contains(_ point: MapPoint) -> Bool {
            point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY
        }
    }

    public struct LatLon: Equatable, Sendable {
        public var lat: Double
        public var lon: Double
        public init(lat: Double, lon: Double) {
            self.lat = lat
            self.lon = lon
        }
    }

    public struct PinPoint: Equatable, Sendable {
        public var id: Int
        public var point: MapPoint
        public init(id: Int, point: MapPoint) {
            self.id = id
            self.point = point
        }
    }

    // MARK: Projection (equirectangular, spec section 6)

    public struct Bounds: Equatable, Sendable {
        public var latMin: Double
        public var latMax: Double
        public var lonMin: Double
        public var lonMax: Double
        public init(latMin: Double, latMax: Double, lonMin: Double, lonMax: Double) {
            self.latMin = latMin
            self.latMax = latMax
            self.lonMin = lonMin
            self.lonMax = lonMax
        }
    }

    /// Bounds the relief image was rendered for: lat 9.8555…9.8865, lon -85.5405…-85.4775.
    public static let bounds = Bounds(latMin: 9.8555, latMax: 9.8865, lonMin: -85.5405, lonMax: -85.4775)

    /// x = (lon + 85.5405) / 0.0630 · width, y = (9.8865 − lat) / 0.0310 · height.
    /// The relief image is stretched to fill the whole frame, so this stays exact at any size.
    public static func project(lat: Double, lon: Double, width: Double, height: Double,
                               bounds: Bounds = UILogicMap.bounds) -> MapPoint {
        let x = (lon - bounds.lonMin) / (bounds.lonMax - bounds.lonMin) * width
        let y = (bounds.latMax - lat) / (bounds.latMax - bounds.latMin) * height
        return MapPoint(x: x, y: y)
    }

    /// Inverse of `project`.
    public static func unproject(x: Double, y: Double, width: Double, height: Double,
                                 bounds: Bounds = UILogicMap.bounds) -> LatLon {
        guard width > 0, height > 0 else { return LatLon(lat: bounds.latMax, lon: bounds.lonMin) }
        let lon = bounds.lonMin + x / width * (bounds.lonMax - bounds.lonMin)
        let lat = bounds.latMax - y / height * (bounds.latMax - bounds.latMin)
        return LatLon(lat: lat, lon: lon)
    }

    public static func isInside(_ point: MapPoint, width: Double, height: Double) -> Bool {
        point.x >= 0 && point.x <= width && point.y >= 0 && point.y <= height
    }

    // MARK: Hit resolution

    /// Minimum touch target and the nearest-pin search radius (pt).
    public static let hitRadius = 44.0

    /// argmin hypot(tap − pin) within `radius`; nil (no change) when no pin is that close.
    public static func nearestPin(tap: MapPoint, pins: [PinPoint], radius: Double = hitRadius) -> Int? {
        var best: (id: Int, distance: Double)?
        for pin in pins {
            let distance = hypot(tap.x - pin.point.x, tap.y - pin.point.y)
            guard distance <= radius else { continue }
            if let current = best, current.distance <= distance { continue }
            best = (pin.id, distance)
        }
        return best?.id
    }

    // MARK: kJ chips

    /// Leader-line chip offsets from the pin (spec section 6, Rev 1). `compact` = iPhone SE.
    public static func chipOffset(pin: Int, week: Bool, compact: Bool) -> MapPoint {
        if week {
            switch pin {
            case 1: return MapPoint(x: -28, y: 10)
            case 2: return MapPoint(x: 23, y: -11)
            case 3: return MapPoint(x: 21, y: -11)
            case 4: return MapPoint(x: -23, y: 10)
            case 5: return MapPoint(x: -8, y: -17)
            case 6: return MapPoint(x: 2, y: 16)
            default: return MapPoint(x: 0, y: -16)
            }
        }
        switch pin {
        case 1: return MapPoint(x: -32, y: 10)
        case 2: return MapPoint(x: 23, y: -12)
        case 3: return MapPoint(x: 22, y: -12)
        case 4: return MapPoint(x: -24, y: 11)
        case 5: return compact ? MapPoint(x: -28, y: -10) : MapPoint(x: -8, y: -16)
        case 6: return MapPoint(x: 0, y: 16)
        default: return MapPoint(x: 0, y: -16)
        }
    }

    /// Rough width of a short bold label, used only to keep chips off the wind pill and the
    /// legend. The drawn chips and pills size themselves to the real text.
    public static func estimatedTextWidth(_ text: String, fontSize: Double) -> Double {
        Double(text.count) * fontSize * 0.6
    }

    /// Chip size estimate: text plus 4 pt padding each side; height from the font.
    public static func estimatedChipSize(text: String, fontSize: Double) -> (width: Double, height: Double) {
        (estimatedTextWidth(text, fontSize: fontSize) + 8, fontSize + 4.5)
    }

    /// Chip centre: pin + offset, kept inside the map, then pushed off any rect in `avoid`
    /// (the wind pill): below it when there is room, otherwise above it.
    public static func chipCenter(pin: MapPoint, offset: MapPoint, chipWidth: Double, chipHeight: Double,
                                  width: Double, height: Double, avoid: [MapRect] = []) -> MapPoint {
        let halfW = chipWidth / 2
        let halfH = chipHeight / 2
        func clamp(_ point: MapPoint) -> MapPoint {
            let lowX = halfW + 2
            let highX = max(lowX, width - halfW - 2)
            let lowY = halfH + 1
            let highY = max(lowY, height - halfH - 1)
            return MapPoint(x: min(max(point.x, lowX), highX), y: min(max(point.y, lowY), highY))
        }
        var center = clamp(MapPoint(x: pin.x + offset.x, y: pin.y + offset.y))
        for rect in avoid {
            let chip = MapRect(x: center.x - halfW, y: center.y - halfH, width: chipWidth, height: chipHeight)
            guard chip.intersects(rect) else { continue }
            let below = rect.maxY + halfH + 1
            if below + halfH <= height {
                center.y = below
            } else {
                center.y = rect.y - halfH - 1
            }
            center = clamp(center)
        }
        return center
    }

    /// Visible chip text: "7.8 kJ"; a missing value reads "— kJ".
    public static func chipText(kj: Double?) -> String {
        guard let kj else { return "\(UILogicUnits.missing) kJ" }
        return UILogicUnits.kj(kj)
    }

    // MARK: Shoreline glow

    /// The seaward edge of the mainland coast: all projected points sorted by x, bucketed every
    /// `bucket` pt, keeping the southernmost (largest y) point of each bucket. Same trace the
    /// design renderer used, so the glow hugs the beach and skips inland river banks.
    public static func glowTrace(coast: [[MapPoint]], bucket: Double = 2.2) -> [MapPoint] {
        guard bucket > 0 else { return [] }
        var best: [Int: MapPoint] = [:]
        for line in coast {
            for point in line {
                let key = Int((point.x / bucket).rounded())
                if let current = best[key], current.y >= point.y { continue }
                best[key] = point
            }
        }
        return best.keys.sorted().compactMap { best[$0] }
    }

    /// Stretches of `trace` within `radius` pt (Euclidean) and `vertical` pt (|dy|) of the pin.
    /// Consecutive trace points form one stretch; each returned stretch has at least 2 points.
    public static func glowSegments(trace: [MapPoint], pin: MapPoint,
                                    radius: Double = 16, vertical: Double = 9) -> [[MapPoint]] {
        var runs: [[MapPoint]] = []
        var current: [MapPoint] = []
        for point in trace {
            let near = hypot(point.x - pin.x, point.y - pin.y) <= radius && abs(point.y - pin.y) <= vertical
            if near {
                current.append(point)
            } else {
                if current.count >= 2 { runs.append(current) }
                current = []
            }
        }
        if current.count >= 2 { runs.append(current) }
        return runs
    }

    // MARK: Shore-dump glyphs

    public enum DumpGlyph: Equatable, Sendable {
        /// Solid red triangle with "!".
        case solid
        /// Faint dashed red ring: dumps at another hour today, not this one (Day only).
        case ring
        case none
    }

    /// Day: solid when the pin dumps at `hour`; ring when it dumps at some other hour that day.
    /// `dumpHours` = clock hours (0…23) whose breaker type is shore dump.
    public static func dayDumpGlyph(dumpHours: [Int], hour: Int) -> DumpGlyph {
        if dumpHours.contains(hour) { return .solid }
        if dumpHours.contains(where: { $0 != hour }) { return .ring }
        return .none
    }

    /// Week: solid when the pin has any dump hour in the week.
    public static func weekDumpGlyph(weekDumpHours: Int) -> DumpGlyph {
        weekDumpHours > 0 ? .solid : .none
    }

    // MARK: VoiceOver pin labels (map pins and bar pills share them)

    public enum PinLabelContext: Equatable, Sendable {
        /// Day map: kJ at `hour`; `dumpHours` = that day's shore-dump clock hours.
        case day(hour: Int, dumpHours: [Int])
        /// Week map: 7-day peak kJ; `dumpHours` = shore-dump hours in the week.
        case week(dumpHours: Int)
        /// History filter: name only.
        case plain
    }

    /// "Pin 6, Carrillo east end, 7.8 kilojoules, shore dump at 4 PM".
    /// Week: "Pin 6, Carrillo east end, 7-day day peak 7.1 kilojoules, shore dump this week".
    /// The dump clause is left out when there is none. "selected" comes from the trait.
    public static func pinSpokenLabel(id: Int, name: String, kj: Double?, context: PinLabelContext) -> String {
        var parts = ["Pin \(id)", name]
        switch context {
        case .plain:
            break
        case let .day(hour, dumpHours):
            parts.append(kj.map { UILogicUnits.spokenKj($0) } ?? "wave energy not available")
            switch dayDumpGlyph(dumpHours: dumpHours, hour: hour) {
            case .solid:
                parts.append("shore dump at \(UILogicUnits.spokenHour(hour))")
            case .ring:
                let others = dumpHours.filter { $0 != hour }.sorted()
                if let first = others.first, let last = others.last {
                    if first == last {
                        parts.append("shore dump today at \(UILogicUnits.spokenHour(first))")
                    } else {
                        parts.append("shore dump today between \(UILogicUnits.spokenHour(first)) and \(UILogicUnits.spokenHour(last))")
                    }
                }
            case .none:
                break
            }
        case let .week(dumpHours):
            parts.append(kj.map { "7-day day peak \(UILogicUnits.spokenKj($0))" } ?? "7-day day peak not available")
            if weekDumpGlyph(weekDumpHours: dumpHours) == .solid {
                parts.append("shore dump this week")
            }
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Legend (numbers come only from UILogicKjScale, spec Rev 2)

    private static func whole(_ value: Double) -> String { "\(Int(value.rounded()))" }

    /// Text left of the gradient swatch: "1" (Day), "7d day peak 1" (Week).
    public static func legendLow(week: Bool) -> String {
        let low = whole(UILogicKjScale.legendMin)
        return week ? "7d day peak \(low)" : low
    }

    /// Text right of the swatch: "8+ kJ".
    public static func legendHigh() -> String { "\(whole(UILogicKjScale.legendMax))+ kJ" }

    /// "dump" (Day), "dump day" (Week).
    public static func legendDumpWord(week: Bool) -> String { week ? "dump day" : "dump" }

    public static let legendReefWord = "reef est."

    /// Whole legend as one line; identical to `UILogicKjScale.dayLegend` / `weekLegend`.
    public static func legendText(week: Bool) -> String {
        "\(legendLow(week: week)) … \(legendHigh()) · ▲ \(legendDumpWord(week: week)) · --- \(legendReefWord)"
    }

    /// "Wave energy, 1 to 8 or more kilojoules. Red triangle, shore dump. Dashed line, estimated reef."
    public static func legendSpoken(week: Bool) -> String {
        let dump = week ? "Red triangle, shore dump this week" : "Red triangle, shore dump"
        return "\(UILogicKjScale.spokenLegend). \(dump). Dashed line, estimated reef."
    }

    /// Widest the bottom-left legend may be: it stops `gap` pt short of the nearest obstacle
    /// (chip or pin dot) that shares its vertical band and lies to its right; otherwise it may run
    /// to `mapWidth − 6`.
    public static func legendMaxWidth(obstacles: [MapRect], legendX: Double, legendTop: Double,
                                      legendBottom: Double, mapWidth: Double, gap: Double = 4) -> Double {
        var limit = mapWidth - 6
        for rect in obstacles where rect.maxY > legendTop && rect.y < legendBottom && rect.maxX > legendX {
            limit = Swift.min(limit, rect.x - gap)
        }
        return Swift.max(0, limit - legendX)
    }

    // MARK: Wind pill

    public struct WindPill: Equatable, Sendable {
        /// "from NE · 14 km/h · gust 24 km/h" / "from NE · 12–22 km/h"
        public var text: String
        /// "Wind from northeast, 14 kilometers per hour, gusts to 24"
        public var spoken: String
        /// Flow-convention arrow: degrees clockwise from up (points where the wind blows toward).
        public var arrowRotation: Double
    }

    /// Day pill for one bay hour; nil (pill hidden) when direction or speed is missing.
    public static func dayWind(fromDeg: Double?, kmh: Double?, gustKmh: Double?) -> WindPill? {
        guard let fromDeg, let kmh else { return nil }
        return WindPill(
            text: UILogicUnits.wind(fromDeg: fromDeg, kmh: kmh, gustKmh: gustKmh),
            spoken: UILogicUnits.spokenWind(fromDeg: fromDeg, kmh: kmh, gustKmh: gustKmh),
            arrowRotation: UILogicUnits.windArrowRotation(fromDeg: fromDeg)
        )
    }

    /// Week pill from the daytime range of the week.
    public static func weekWind(fromDeg: Double, minKmh: Double, maxKmh: Double) -> WindPill {
        let low = Int(minKmh.rounded())
        let high = Int(maxKmh.rounded())
        return WindPill(
            text: UILogicUnits.windRange(fromDeg: fromDeg, minKmh: minKmh, maxKmh: maxKmh),
            spoken: "Wind from \(UILogicUnits.compassSpoken(fromDeg)), \(low) to \(high) kilometers per hour",
            arrowRotation: UILogicUnits.windArrowRotation(fromDeg: fromDeg)
        )
    }
}
