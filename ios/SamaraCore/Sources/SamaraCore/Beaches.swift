import Foundation

/// The Build 5 per-beach files: `docs/beaches.json` (kind "forecast", 7 days) and
/// `docs/history/beaches-history.json` (kind "history", every date from 2026-12-05).
/// Field names and units: docs/DATA-CONTRACT-build5.md. Schema: pipeline/schema/beaches.schema.json.
///
/// Every hourly array has 24 entries (index = hour 0-23 Costa Rica time); `nil` = no data.
/// `breaker_type` decodes into `WaveBreakerType` (BeachModel.swift); an unknown string is a decode error.
/// The old `ConditionsFile` (schema_version 1) is separate and unchanged.
public struct BeachesFile: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var kind: Kind
    public var generatedAt: Date
    public var timezone: String
    public var model: Model
    public var sources: Sources
    public var pins: [Pin]
    public var days: [Day]
    /// Forecast file only.
    public var week: Week?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case kind
        case generatedAt = "generated_at"
        case timezone, model, sources, pins, days, week
    }

    public enum Kind: String, Codable, Sendable {
        case forecast, history
    }

    public static let pinKeys = [
        "samara_north", "samara_town", "samara_south", "carrillo_west", "carrillo_middle", "carrillo_east",
    ]
    public static let hoursPerDay = 24

    // MARK: Decoding and encoding

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(decodeBeachDate)
        return decoder
    }

    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom(encodeBeachDate)
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func decode(_ data: Data) throws -> BeachesFile {
        try decoder().decode(BeachesFile.self, from: data)
    }

    public func encoded() throws -> Data {
        try BeachesFile.encoder().encode(self)
    }

    // MARK: Lookups

    /// Day by CR calendar date string, e.g. "2027-01-02".
    public func day(_ date: String) -> Day? {
        days.first { $0.date == date }
    }

    /// Day containing this instant on the Costa Rica calendar.
    public func day(on instant: Date) -> Day? {
        day(beachIsoDay(instant))
    }

    /// Static pin data by key ("carrillo_east") or id ("P6").
    public func pin(_ keyOrId: String) -> Pin? {
        pins.first { $0.key == keyOrId || $0.id == keyOrId }
    }

    /// One pin's hourly arrays and summary for one date.
    public func pinDay(_ key: String, on date: String) -> PinDay? {
        day(date)?.pins[key]
    }

    public var firstDate: String? { days.first?.date }
    public var lastDate: String? { days.last?.date }
}

// MARK: - Model constants and sources

extension BeachesFile {
    public struct Range3: Codable, Equatable, Sendable {
        public var lo: Double
        public var mid: Double
        public var hi: Double
    }

    public struct Model: Codable, Equatable, Sendable {
        public var name: String
        public var version: String
        public var energyFormula: String
        /// kJ per m² s² (textbook, about 0.981).
        public var energyConstant: Double
        public var tideScale: Range3
        public var reefGamma: Range3
        public var referenceTideTableM: Double
        public var dailyReferenceHours: [Int]
        public var daylightHours: [Int]
        public var iribarrenSpillingBelow: Double
        public var iribarrenPlungingTo: Double
        public var shoreDumpWithinFt: Double
        public var uncertaintyDraws: Int
        public var rangePercentiles: [Int]
        public var breakerTypesAssumeCalmAir: Bool

        enum CodingKeys: String, CodingKey {
            case name, version
            case energyFormula = "energy_formula"
            case energyConstant = "energy_constant"
            case tideScale = "tide_scale"
            case reefGamma = "reef_gamma"
            case referenceTideTableM = "reference_tide_table_m"
            case dailyReferenceHours = "daily_reference_hours"
            case daylightHours = "daylight_hours"
            case iribarrenSpillingBelow = "iribarren_spilling_below"
            case iribarrenPlungingTo = "iribarren_plunging_to"
            case shoreDumpWithinFt = "shore_dump_within_ft"
            case uncertaintyDraws = "uncertainty_draws"
            case rangePercentiles = "range_percentiles"
            case breakerTypesAssumeCalmAir = "breaker_types_assume_calm_air"
        }
    }

    public struct Sources: Codable, Equatable, Sendable {
        public var marine: Marine
        public var weather: Weather
        public var tides: Tides

        public struct Marine: Codable, Equatable, Sendable {
            public var provider: String
            public var model: String
            public var requestedLat: Double
            public var requestedLon: Double
            public var gridLat: Double?
            public var gridLon: Double?
            public var expectedGridLat: Double
            public var expectedGridLon: Double
            public var gridChanged: Bool
            public var asOf: Date?
            public var ok: Bool

            enum CodingKeys: String, CodingKey {
                case provider, model
                case requestedLat = "requested_lat"
                case requestedLon = "requested_lon"
                case gridLat = "grid_lat"
                case gridLon = "grid_lon"
                case expectedGridLat = "expected_grid_lat"
                case expectedGridLon = "expected_grid_lon"
                case gridChanged = "grid_changed"
                case asOf = "as_of"
                case ok
            }
        }

        public struct Weather: Codable, Equatable, Sendable {
            public var provider: String
            public var requestedLat: Double
            public var requestedLon: Double
            public var gridLat: Double?
            public var gridLon: Double?
            public var asOf: Date?
            public var ok: Bool

            enum CodingKeys: String, CodingKey {
                case provider
                case requestedLat = "requested_lat"
                case requestedLon = "requested_lon"
                case gridLat = "grid_lat"
                case gridLon = "grid_lon"
                case asOf = "as_of"
                case ok
            }
        }

        public struct Tides: Codable, Equatable, Sendable {
            public var provider: String
            public var station: String
            public var datum: String
            public var ok: Bool
        }
    }
}

// MARK: - Static pins

extension BeachesFile {
    public struct Pin: Codable, Equatable, Sendable, Identifiable {
        /// "P1" ... "P6".
        public var id: String
        /// "samara_north" ... "carrillo_east"; the key of `Day.pins` and `Week.pins`.
        public var key: String
        public var name: String
        public var shortName: String
        /// "samara" or "carrillo".
        public var beach: String
        public var lat: Double
        public var lon: Double
        public var shoreNormalDeg: Double
        /// `[from, to]` bearings with no land in the way.
        public var openWindowDeg: [[Double]]
        /// The part of the open window that also misses mapped reef and rock lines.
        public var clearWindowDeg: [[Double]]
        /// Height factor (lo, mid, hi).
        public var localFactor: Range3
        /// Fixed year-round quartiles of this pin's daily reference kJ. Plain reference numbers, not a rating.
        public var referenceKj: ReferenceKJ

        /// 1 ... 6, the number shown on the pin bar.
        public var number: Int? { Int(id.dropFirst()) }

        enum CodingKeys: String, CodingKey {
            case id, key, name
            case shortName = "short_name"
            case beach, lat, lon
            case shoreNormalDeg = "shore_normal_deg"
            case openWindowDeg = "open_window_deg"
            case clearWindowDeg = "clear_window_deg"
            case localFactor = "local_factor"
            case referenceKj = "reference_kj"
        }
    }

    public struct ReferenceKJ: Codable, Equatable, Sendable {
        public var q1: Double
        public var median: Double
        public var q3: Double
        public var p90: Double
    }
}

// MARK: - Day

extension BeachesFile {
    public struct Day: Codable, Equatable, Sendable, Identifiable {
        /// CR calendar date "2027-01-02".
        public var date: String
        /// "Sat".
        public var weekday: String
        public var dataKind: DataKind
        /// All 24 hours have wave inputs and weather.
        public var complete: Bool
        public var sunrise: Date?
        public var sunset: Date?
        /// Every high and low on the date plus the last one before and the first one after.
        public var tideExtrema: [TideExtremum]
        /// 00:00 ... 23:00 CR.
        public var times: [Date]
        public var bay: Bay
        public var baySummary: BaySummary
        /// Keyed by pin key.
        public var pins: [String: PinDay]

        public var id: String { date }

        enum CodingKeys: String, CodingKey {
            case date, weekday
            case dataKind = "data_kind"
            case complete, sunrise, sunset
            case tideExtrema = "tide_extrema"
            case times, bay
            case baySummary = "bay_summary"
            case pins
        }

        public enum DataKind: String, Codable, Sendable {
            case forecast, hindcast
        }

        public func pin(_ key: String) -> PinDay? { pins[key] }

        /// Pin days in P1 ... P6 order (missing keys skipped).
        public var orderedPins: [(key: String, day: PinDay)] {
            BeachesFile.pinKeys.compactMap { key in pins[key].map { (key, $0) } }
        }

        /// Hour index 0-23 of an instant on this day (CR clock), or nil if the instant is another day.
        public func hourIndex(of instant: Date) -> Int? {
            guard beachIsoDay(instant) == date else { return nil }
            let hour = CostaRica.calendar.component(.hour, from: instant)
            return (0..<BeachesFile.hoursPerDay).contains(hour) ? hour : nil
        }
    }

    public struct TideExtremum: Codable, Equatable, Sendable {
        public var time: Date
        /// "H" or "L".
        public var kind: Kind
        /// Puntarenas table height, ft MLLW.
        public var tableFt: Double
        /// 0.78 × table.
        public var realFt: Double

        public var isHigh: Bool { kind == .high }

        public enum Kind: String, Codable, Sendable {
            case high = "H"
            case low = "L"
        }

        enum CodingKeys: String, CodingKey {
            case time, kind
            case tableFt = "table_ft"
            case realFt = "real_ft"
        }
    }

    /// Hourly arrays shared by all pins.
    public struct Bay: Codable, Equatable, Sendable {
        public var tideFt: [Double?]
        public var tideRealFt: [Double?]
        public var uvIndex: [Double?]
        public var windKmh: [Double?]
        public var windGustKmh: [Double?]
        public var windFromDeg: [Double?]
        public var cloudPct: [Double?]
        public var rainProbPct: [Double?]
        public var rainMm: [Double?]
        public var tempC: [Double?]
        public var rhPct: [Double?]
        public var wbgtSunC: [Double?]
        public var wbgtShadeC: [Double?]
        public var swellM: [Double?]
        public var swellPeriodS: [Double?]
        public var swellFromDeg: [Double?]
        public var swell2M: [Double?]
        public var swell2PeriodS: [Double?]
        public var swell2FromDeg: [Double?]
        public var windseaM: [Double?]
        public var windseaPeriodS: [Double?]
        public var windseaFromDeg: [Double?]
        public var kjOffshore: [Double?]

        enum CodingKeys: String, CodingKey {
            case tideFt = "tide_ft"
            case tideRealFt = "tide_real_ft"
            case uvIndex = "uv_index"
            case windKmh = "wind_kmh"
            case windGustKmh = "wind_gust_kmh"
            case windFromDeg = "wind_from_deg"
            case cloudPct = "cloud_pct"
            case rainProbPct = "rain_prob_pct"
            case rainMm = "rain_mm"
            case tempC = "temp_c"
            case rhPct = "rh_pct"
            case wbgtSunC = "wbgt_sun_c"
            case wbgtShadeC = "wbgt_shade_c"
            case swellM = "swell_m"
            case swellPeriodS = "swell_period_s"
            case swellFromDeg = "swell_from_deg"
            case swell2M = "swell2_m"
            case swell2PeriodS = "swell2_period_s"
            case swell2FromDeg = "swell2_from_deg"
            case windseaM = "windsea_m"
            case windseaPeriodS = "windsea_period_s"
            case windseaFromDeg = "windsea_from_deg"
            case kjOffshore = "kj_offshore"
        }

        /// Every array with its contract name, for structure checks.
        public var allArrays: [(name: String, values: [Double?])] {
            [
                ("tide_ft", tideFt), ("tide_real_ft", tideRealFt), ("uv_index", uvIndex), ("wind_kmh", windKmh),
                ("wind_gust_kmh", windGustKmh), ("wind_from_deg", windFromDeg), ("cloud_pct", cloudPct),
                ("rain_prob_pct", rainProbPct), ("rain_mm", rainMm), ("temp_c", tempC), ("rh_pct", rhPct),
                ("wbgt_sun_c", wbgtSunC), ("wbgt_shade_c", wbgtShadeC), ("swell_m", swellM),
                ("swell_period_s", swellPeriodS), ("swell_from_deg", swellFromDeg), ("swell2_m", swell2M),
                ("swell2_period_s", swell2PeriodS), ("swell2_from_deg", swell2FromDeg), ("windsea_m", windseaM),
                ("windsea_period_s", windseaPeriodS), ("windsea_from_deg", windseaFromDeg),
                ("kj_offshore", kjOffshore),
            ]
        }
    }

    public struct BaySummary: Codable, Equatable, Sendable {
        public var uvMax: Double?
        public var windKmhMin: Double?
        public var windKmhMax: Double?
        public var gustKmhMax: Double?
        public var cloudPctMean: Double?
        public var rainProbPctMax: Double?
        public var rainMmTotal: Double?
        public var wbgtSunMaxC: Double?

        enum CodingKeys: String, CodingKey {
            case uvMax = "uv_max"
            case windKmhMin = "wind_kmh_min"
            case windKmhMax = "wind_kmh_max"
            case gustKmhMax = "gust_kmh_max"
            case cloudPctMean = "cloud_pct_mean"
            case rainProbPctMax = "rain_prob_pct_max"
            case rainMmTotal = "rain_mm_total"
            case wbgtSunMaxC = "wbgt_sun_max_c"
        }
    }

    /// One pin on one day.
    public struct PinDay: Codable, Equatable, Sendable {
        /// Beach wave energy, kJ per metre of crest per wave (textbook constant).
        public var kj: [Double?]
        /// Significant breaker height, ft.
        public var breakerFt: [Double?]
        /// Break distance from the waterline, ft, central run (the design spec's "p50"). nil when flat.
        public var breakFt: [Double?]
        public var breakFtP10: [Double?]
        public var breakFtP90: [Double?]
        public var iribarren: [Double?]
        public var breakerType: [WaveBreakerType?]
        public var summary: PinSummary

        enum CodingKeys: String, CodingKey {
            case kj
            case breakerFt = "breaker_ft"
            case breakFt = "break_ft"
            case breakFtP10 = "break_ft_p10"
            case breakFtP90 = "break_ft_p90"
            case iribarren
            case breakerType = "breaker_type"
            case summary
        }

        /// All values at one hour index (0-23); nil fields outside the range.
        public func hour(_ index: Int) -> PinHour {
            PinHour(
                kj: kj.value(at: index),
                breakerFt: breakerFt.value(at: index),
                breakFt: breakFt.value(at: index),
                breakFtP10: breakFtP10.value(at: index),
                breakFtP90: breakFtP90.value(at: index),
                iribarren: iribarren.value(at: index),
                breakerType: breakerType.indices.contains(index) ? breakerType[index] : nil
            )
        }

        /// True when the pin shore-dumps at any hour of the day.
        public var dumpsToday: Bool { breakerType.contains(.shoreDump) }

        public var allNumericArrays: [(name: String, values: [Double?])] {
            [("kj", kj), ("breaker_ft", breakerFt), ("break_ft", breakFt), ("break_ft_p10", breakFtP10),
             ("break_ft_p90", breakFtP90), ("iribarren", iribarren)]
        }
    }

    /// One pin at one hour, e.g. for the scrub readout or a field-note snapshot.
    public struct PinHour: Equatable, Sendable {
        public var kj: Double?
        public var breakerFt: Double?
        public var breakFt: Double?
        public var breakFtP10: Double?
        public var breakFtP90: Double?
        public var iribarren: Double?
        public var breakerType: WaveBreakerType?
    }

    public struct PinSummary: Codable, Equatable, Sendable {
        /// Largest hourly kJ of the 24 hours, and when.
        public var peakKj: Double?
        public var peakTime: Date?
        /// Over daylight hours 06:00-18:00.
        public var minKj: Double?
        public var maxKj: Double?
        /// Median of 06:00-21:00 with the tide at the reference mid-tide; compare with `Pin.referenceKj`.
        public var refKj: Double?
        public var dumpHours: Int
        public var dumpHoursDaylight: Int

        enum CodingKeys: String, CodingKey {
            case peakKj = "peak_kj"
            case peakTime = "peak_time"
            case minKj = "min_kj"
            case maxKj = "max_kj"
            case refKj = "ref_kj"
            case dumpHours = "dump_hours"
            case dumpHoursDaylight = "dump_hours_daylight"
        }
    }
}

// MARK: - Week (forecast file only)

extension BeachesFile {
    public struct Week: Codable, Equatable, Sendable {
        /// Keyed by pin key, over the 7 days.
        public var pins: [String: WeekPin]
    }

    public struct WeekPin: Codable, Equatable, Sendable {
        public var peakKj: Double?
        public var peakTime: Date?
        public var dumpHours: Int

        enum CodingKeys: String, CodingKey {
            case peakKj = "peak_kj"
            case peakTime = "peak_time"
            case dumpHours = "dump_hours"
        }
    }
}

// MARK: - Hourly helpers

extension Array where Element == Double? {
    /// Value at an hour index, nil when missing or out of range.
    public func value(at index: Int) -> Double? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Dates (same ISO 8601 handling as Conditions.swift; encodes with the CR offset)

private func decodeBeachDate(_ decoder: Decoder) throws -> Date {
    let container = try decoder.singleValueContainer()
    let text = try container.decode(String.self)
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime]
    if let date = parser.date(from: text) { return date }
    parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = parser.date(from: text) { return date }
    throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date \(text)")
}

private func encodeBeachDate(_ date: Date, _ encoder: Encoder) throws {
    let formatter = ISO8601DateFormatter()
    formatter.timeZone = CostaRica.zone
    formatter.formatOptions = [.withInternetDateTime]
    var container = encoder.singleValueContainer()
    try container.encode(formatter.string(from: date))
}

private func beachIsoDay(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.calendar = CostaRica.calendar
    formatter.timeZone = CostaRica.zone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
}
