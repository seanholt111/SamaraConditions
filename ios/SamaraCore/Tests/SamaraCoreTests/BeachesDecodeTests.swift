import Foundation
import XCTest
@testable import SamaraCore

/// Decodes the per-beach contract (docs/DATA-CONTRACT-build5.md): the real 2-day fixture from the test
/// bundle, and a small sample built here so the decoder is exercised even before the fixture exists.
final class BeachesDecodeTests: XCTestCase {
    // MARK: Real fixture

    private func fixtureData() throws -> Data {
        guard let url = Bundle.module.url(forResource: "beaches.fixture", withExtension: "json") else {
            throw XCTSkip("Resources/beaches.fixture.json not generated yet")
        }
        return try Data(contentsOf: url)
    }

    func testFixtureStructure() throws {
        let file = try BeachesFile.decode(fixtureData())
        try checkStructure(file)
        XCTAssertGreaterThanOrEqual(file.days.count, 1)
    }

    func testFixtureRoundTrip() throws {
        let file = try BeachesFile.decode(fixtureData())
        let again = try BeachesFile.decode(file.encoded())
        XCTAssertEqual(file, again)
    }

    func testFixtureHasNoUnknownBreakerStrings() throws {
        // Decoding would already fail on an unknown string; this also checks the raw text.
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: fixtureData()) as? [String: Any])
        let allowed: Set<String> = Set(WaveBreakerType.allCases.map(\.rawValue))
        for day in try XCTUnwrap(json["days"] as? [[String: Any]]) {
            let pins = try XCTUnwrap(day["pins"] as? [String: [String: Any]])
            for (key, pin) in pins {
                let types = try XCTUnwrap(pin["breaker_type"] as? [Any])
                for value in types {
                    if value is NSNull { continue }
                    let text = try XCTUnwrap(value as? String, "\(key) breaker_type not a string")
                    XCTAssertTrue(allowed.contains(text), "\(key) unknown breaker type \(text)")
                }
            }
        }
    }

    // MARK: Built-in sample

    func testSampleStructureAndLookups() throws {
        let file = try BeachesFile.decode(sampleData())
        try checkStructure(file)
        XCTAssertEqual(file.kind, .forecast)
        XCTAssertEqual(file.days.count, 2)
        XCTAssertEqual(file.model.energyConstant, 0.98121, accuracy: 1e-9)
        XCTAssertTrue(file.model.breakerTypesAssumeCalmAir)
        XCTAssertEqual(file.pin("P6")?.key, "carrillo_east")
        XCTAssertEqual(file.pin("samara_town")?.number, 2)

        let day = try XCTUnwrap(file.day("2027-01-02"))
        XCTAssertEqual(day.dataKind, .forecast)
        XCTAssertEqual(CostaRica.clock(day.times[16]), "4:00p")
        XCTAssertEqual(day.hourIndex(of: day.times[16].addingTimeInterval(1800)), 16)
        XCTAssertNil(day.hourIndex(of: day.times[0].addingTimeInterval(-60)))
        XCTAssertEqual(file.day(on: day.times[10])?.date, "2027-01-02")
        XCTAssertNil(file.day("2027-02-01"))

        let east = try XCTUnwrap(file.pinDay("carrillo_east", on: "2027-01-02"))
        let hour = east.hour(15)
        XCTAssertEqual(hour.breakerType, .shoreDump)
        XCTAssertEqual(hour.breakFt, 32.0)
        XCTAssertEqual(hour.kj, 5.5)
        XCTAssertEqual(east.hour(2).breakerType, .flat)
        XCTAssertNil(east.hour(2).breakFt)
        XCTAssertNil(east.hour(24).kj)
        XCTAssertTrue(east.dumpsToday)
        XCTAssertEqual(east.summary.dumpHours, 1)
        XCTAssertEqual(day.bay.uvIndex.value(at: 12), 10.0)
        XCTAssertNil(day.bay.uvIndex.value(at: 3))
        XCTAssertEqual(day.tideExtrema.first?.kind, .high)
        XCTAssertEqual(file.week?.pins["carrillo_east"]?.dumpHours, 2)
        XCTAssertEqual(day.orderedPins.map(\.key), BeachesFile.pinKeys)
    }

    func testSampleRoundTrip() throws {
        let file = try BeachesFile.decode(sampleData())
        let encoded = try file.encoded()
        XCTAssertEqual(try BeachesFile.decode(encoded), file)
        let text = try XCTUnwrap(String(data: encoded, encoding: .utf8))
        XCTAssertTrue(text.contains("\"2027-01-02T16:00:00-06:00\""), "dates re-encode with the CR offset")
        XCTAssertTrue(text.contains("\"shore_dump\""))
    }

    func testUnknownBreakerStringFailsToDecode() throws {
        var json = try sampleObject()
        var days = json["days"] as! [[String: Any]]
        var pins = days[0]["pins"] as! [String: [String: Any]]
        var types = pins["samara_town"]!["breaker_type"] as! [Any]
        types[5] = "calm"
        pins["samara_town"]!["breaker_type"] = types
        days[0]["pins"] = pins
        json["days"] = days
        let data = try JSONSerialization.data(withJSONObject: json)
        XCTAssertThrowsError(try BeachesFile.decode(data))
    }

    // MARK: Shared checks

    private func checkStructure(_ file: BeachesFile, line: UInt = #line) throws {
        XCTAssertEqual(file.schemaVersion, 2, line: line)
        XCTAssertEqual(file.timezone, "America/Costa_Rica", line: line)
        XCTAssertEqual(file.pins.map(\.id), ["P1", "P2", "P3", "P4", "P5", "P6"], line: line)
        XCTAssertEqual(file.pins.map(\.key), BeachesFile.pinKeys, line: line)
        for pin in file.pins {
            XCTAssertGreaterThan(pin.referenceKj.median, 0, "\(pin.key) reference_kj", line: line)
            XCTAssertLessThanOrEqual(pin.referenceKj.q1, pin.referenceKj.median, line: line)
            XCTAssertLessThanOrEqual(pin.referenceKj.median, pin.referenceKj.q3, line: line)
            XCTAssertLessThanOrEqual(pin.referenceKj.q3, pin.referenceKj.p90, line: line)
        }
        if file.kind == .forecast {
            XCTAssertNotNil(file.week, line: line)
            XCTAssertEqual(Set(file.week.map { Array($0.pins.keys) } ?? []), Set(BeachesFile.pinKeys), line: line)
        }
        for day in file.days {
            XCTAssertEqual(day.times.count, 24, day.date, line: line)
            for (name, values) in day.bay.allArrays {
                XCTAssertEqual(values.count, 24, "\(day.date) bay.\(name)", line: line)
            }
            XCTAssertEqual(Set(day.pins.keys), Set(BeachesFile.pinKeys), day.date, line: line)
            for (key, pin) in day.orderedPins {
                for (name, values) in pin.allNumericArrays {
                    XCTAssertEqual(values.count, 24, "\(day.date) \(key).\(name)", line: line)
                }
                XCTAssertEqual(pin.breakerType.count, 24, "\(day.date) \(key).breaker_type", line: line)
                XCTAssertEqual(pin.summary.dumpHours, pin.breakerType.filter { $0 == .shoreDump }.count,
                               "\(day.date) \(key) dump_hours", line: line)
                for (index, type) in pin.breakerType.enumerated() where type == .flat {
                    XCTAssertNil(pin.breakFt[index], "\(day.date) \(key) flat at \(index) with a distance", line: line)
                }
            }
        }
    }

    // MARK: Sample builder (mirrors pipeline/tests/test_beach_contract.py `_sample`)

    private func sampleData() throws -> Data {
        try JSONSerialization.data(withJSONObject: sampleObject())
    }

    private func sampleObject() throws -> [String: Any] {
        let pinRows: [(String, String, String, String, String)] = [
            ("P1", "samara_north", "Sámara north end", "Sámara N", "samara"),
            ("P2", "samara_town", "Sámara town center", "Sámara town", "samara"),
            ("P3", "samara_south", "Sámara south end", "Sámara S", "samara"),
            ("P4", "carrillo_west", "Carrillo west end", "Carrillo W", "carrillo"),
            ("P5", "carrillo_middle", "Carrillo middle", "Carrillo M", "carrillo"),
            ("P6", "carrillo_east", "Carrillo east end", "Carrillo E", "carrillo"),
        ]
        let pins: [[String: Any]] = pinRows.map { row in
            [
                "id": row.0, "key": row.1, "name": row.2, "short_name": row.3, "beach": row.4,
                "lat": 9.87, "lon": -85.52, "shore_normal_deg": 180,
                "open_window_deg": [[136, 209]], "clear_window_deg": [[174, 193]],
                "local_factor": ["lo": 0.26, "mid": 0.4, "hi": 0.66],
                "reference_kj": ["q1": 3.3, "median": 5.05, "q3": 7.9, "p90": 11.25],
            ]
        }
        let null = NSNull()
        func day(_ date: String, _ weekday: String) -> [String: Any] {
            let times = (0..<24).map { "\(date)T\($0 < 10 ? "0" : "")\($0):00:00-06:00" }
            let kj: [Any] = (0..<24).map { Double(40 + $0) / 10 }
            var types: [Any] = Array(repeating: "spilling", count: 24)
            types[15] = "shore_dump"
            types[2] = "flat"
            types[3] = null
            var brk: [Any] = Array(repeating: 60.0, count: 24)
            brk[15] = 32.0
            brk[2] = null
            brk[3] = null
            let pin: [String: Any] = [
                "kj": kj, "breaker_ft": Array(repeating: 1.5, count: 24), "break_ft": brk,
                "break_ft_p10": brk, "break_ft_p90": brk, "iribarren": Array(repeating: 0.35, count: 24),
                "breaker_type": types,
                "summary": [
                    "peak_kj": 6.3, "peak_time": times[23], "min_kj": 4.6, "max_kj": 5.8, "ref_kj": 5.1,
                    "dump_hours": 1, "dump_hours_daylight": 1,
                ] as [String: Any],
            ]
            var uv: [Any] = Array(repeating: 1.0, count: 24)
            uv[3] = null
            uv[12] = 10.0
            let names = [
                "tide_ft", "tide_real_ft", "wind_kmh", "wind_gust_kmh", "wind_from_deg", "cloud_pct",
                "rain_prob_pct", "rain_mm", "temp_c", "rh_pct", "wbgt_sun_c", "wbgt_shade_c", "swell_m",
                "swell_period_s", "swell_from_deg", "swell2_m", "swell2_period_s", "swell2_from_deg", "windsea_m",
                "windsea_period_s", "windsea_from_deg", "kj_offshore",
            ]
            var bay: [String: Any] = ["uv_index": uv]
            for name in names { bay[name] = Array(repeating: 1.0, count: 24) }
            var pinDays: [String: Any] = [:]
            for row in pinRows { pinDays[row.1] = pin }
            return [
                "date": date, "weekday": weekday, "data_kind": "forecast", "complete": true,
                "sunrise": "\(date)T05:48:00-06:00", "sunset": null,
                "tide_extrema": [
                    ["time": "\(date)T09:29:00-06:00", "kind": "H", "table_ft": 7.5, "real_ft": 5.9],
                    ["time": "\(date)T15:27:00-06:00", "kind": "L", "table_ft": 1.5, "real_ft": 1.2],
                ],
                "times": times, "bay": bay,
                "bay_summary": [
                    "uv_max": 10.0, "wind_kmh_min": 8.0, "wind_kmh_max": 22.0, "gust_kmh_max": 38.0,
                    "cloud_pct_mean": 38.0, "rain_prob_pct_max": 8.0, "rain_mm_total": 0.0, "wbgt_sun_max_c": null,
                ] as [String: Any],
                "pins": pinDays,
            ]
        }
        var weekPins: [String: Any] = [:]
        for row in pinRows {
            weekPins[row.1] = ["peak_kj": 6.3, "peak_time": "2027-01-02T23:00:00-06:00", "dump_hours": 2]
        }
        return [
            "schema_version": 2, "kind": "forecast", "generated_at": "2027-01-02T06:05:00-06:00",
            "timezone": "America/Costa_Rica",
            "model": [
                "name": "per-beach-breaking", "version": "5.0.0", "energy_formula": "rho*g^2*Hs^2*T^2/(32*pi)/1000",
                "energy_constant": 0.98121, "tide_scale": ["lo": 0.72, "mid": 0.78, "hi": 0.84],
                "reef_gamma": ["lo": 0.40, "mid": 0.55, "hi": 0.70], "reference_tide_table_m": 1.4,
                "daily_reference_hours": [6, 21], "daylight_hours": [6, 18], "iribarren_spilling_below": 0.4,
                "iribarren_plunging_to": 2.0, "shore_dump_within_ft": 50, "uncertainty_draws": 400,
                "range_percentiles": [10, 90], "breaker_types_assume_calm_air": true,
            ] as [String: Any],
            "sources": [
                "marine": [
                    "provider": "open-meteo", "model": "meteofrance_wave", "requested_lat": 9.87,
                    "requested_lon": -85.52, "grid_lat": 9.8333, "grid_lon": -85.5, "expected_grid_lat": 9.8333,
                    "expected_grid_lon": -85.5, "grid_changed": false, "as_of": "2027-01-02T06:00:00-06:00",
                    "ok": true,
                ] as [String: Any],
                "weather": [
                    "provider": "open-meteo", "requested_lat": 9.88, "requested_lon": -85.53, "grid_lat": null,
                    "grid_lon": null, "as_of": null, "ok": false,
                ] as [String: Any],
                "tides": ["provider": "NOAA CO-OPS", "station": "9684403", "datum": "MLLW", "ok": true] as [String: Any],
            ] as [String: Any],
            "pins": pins,
            "days": [day("2027-01-02", "Sat"), day("2027-01-03", "Sun")],
            "week": ["pins": weekPins],
        ]
    }
}
