// ConditionsV2Shim.swift
//
// JOB B SHIM (loop 5.01b, branch claude/build5-ui). TEMPORARY.
//
// These Codable types mirror the ConditionsFile v2 contract as written in section 12 of the
// Build 5 design spec. Job A (loop 5.01a) is writing the real contract types in SamaraCore on
// its own branch. At merge (loop 5.01c) this whole file is DELETED and
// `BeachSnapshotBuilder` in BeachConditionsAdapter.swift is pointed at Job A's types instead.
//
// Nothing outside BeachConditionsAdapter.swift may reference a `V2…` type. Views read only
// the view-model values (`BeachSnapshot`, `DayVM`, `PinVM`, …).
//
// JSON keys are snake_case (decoded with `.convertFromSnakeCase`):
//   schema_version, generated_at, timezone, feeds, validation, alerts, pins[], tides[], days[]
//   days[].date, sunrise, sunset, hourly[] (bay-wide), pins[] (per pin: peak_kj, min_kj,
//   dump_hours, hourly[] with kj, break_ft_p10/p50/p90, breaker_type)
// The history file has the same day shape under `history[]`.

import Foundation

struct V2ConditionsFile: Codable, Equatable {
    var schemaVersion: Int
    var generatedAt: Date
    var timezone: String
    var feeds: V2Feeds
    /// Per-field and per-pin validation flags. Missing block or missing key = unvalidated.
    var validation: V2Validation?
    var alerts: [V2Alert]?
    var pins: [V2Pin]
    var tides: [V2TidePoint]
    var days: [V2Day]
}

struct V2HistoryFile: Codable, Equatable {
    var schemaVersion: Int
    var generatedAt: Date
    var validation: V2Validation?
    /// Every past day from Dec 5 2026, oldest first.
    var history: [V2Day]
}

struct V2Feeds: Codable, Equatable {
    var forecast: V2FeedStamp
    var marine: V2FeedStamp
    var imn: V2FeedStamp
    var tides: V2FeedStamp
}

struct V2FeedStamp: Codable, Equatable {
    var asOf: Date
    var ok: Bool
    var source: String
}

/// Values are "validated" or "unvalidated". Field keys: kj, break_ft, breaker_type, tide, wind,
/// uv_index, cloud_rain, wbgt, history. Pin keys: "1"…"6".
struct V2Validation: Codable, Equatable {
    var fields: [String: String]?
    var pins: [String: String]?
}

struct V2Alert: Codable, Equatable {
    var title: String
    var summary: String
    var url: String
    var expires: String?
}

struct V2Pin: Codable, Equatable {
    var id: Int
    var name: String
    var shortName: String
    var lat: Double
    var lon: Double
}

struct V2TidePoint: Codable, Equatable {
    var time: Date
    /// "H" or "L"
    var type: String
    var ft: Double
}

struct V2Day: Codable, Equatable {
    /// "2027-01-02" (America/Costa_Rica)
    var date: String
    var sunrise: Date
    var sunset: Date
    /// Bay-wide hours, local midnight to 23:00.
    var hourly: [V2BayHour]
    var pins: [V2PinDay]
    /// Optional per-day tide extrema (history days carry their own; forecast days may use the
    /// file-level `tides[]`).
    var tides: [V2TidePoint]?
}

struct V2BayHour: Codable, Equatable {
    var time: Date
    var tideFt: Double?
    var windKmh: Double?
    var windGustKmh: Double?
    var windFromDeg: Double?
    var uvIndex: Double?
    var cloudPct: Double?
    var rainProbPct: Double?
    var rainMm: Double?
    var wbgtSunC: Double?
    var wbgtShadeC: Double?
}

struct V2PinDay: Codable, Equatable {
    var id: Int
    var peakKj: Double?
    var minKj: Double?
    var dumpHours: Int?
    var hourly: [V2PinHour]
}

struct V2PinHour: Codable, Equatable {
    var kj: Double?
    var breakFtP10: Double?
    var breakFtP50: Double?
    var breakFtP90: Double?
    /// "spilling" | "plunging" | "shore_dump"
    var breakerType: String?
}

enum V2JSON {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            let parser = ISO8601DateFormatter()
            parser.formatOptions = [.withInternetDateTime]
            if let date = parser.date(from: text) { return date }
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = parser.date(from: text) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date \(text)")
        }
        return decoder
    }

    static func conditions(_ data: Data) throws -> V2ConditionsFile {
        try decoder().decode(V2ConditionsFile.self, from: data)
    }

    static func history(_ data: Data) throws -> V2HistoryFile {
        try decoder().decode(V2HistoryFile.self, from: data)
    }
}
