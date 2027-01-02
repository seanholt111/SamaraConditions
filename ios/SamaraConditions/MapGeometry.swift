// MapGeometry.swift
//
// Bundled map line work for the comparison map (spec section 6) and the per-pin state that the
// map and the 6-pin bar share. Reads only our own bundled JSON resources and view-model values.

import Foundation
import SamaraCore

/// Coastline and estimated reef lines, in lat/lon, from the bundled resources
/// `samara-coast.json` (OpenStreetMap coastline) and `samara-reefs-est.json` (traced reefs).
struct MapGeometry {
    /// Mainland coast runs, used for the thin shore line and the kJ glow trace.
    var mainland: [[UILogicMap.LatLon]]
    /// Closed island outlines (thin shore line only).
    var islands: [[UILogicMap.LatLon]]
    var reefLines: [[UILogicMap.LatLon]]
    var reefLoops: [[UILogicMap.LatLon]]

    static let empty = MapGeometry(mainland: [], islands: [], reefLines: [], reefLoops: [])

    /// Loaded once from the main bundle. Missing or unreadable files give empty layers.
    static let shared: MapGeometry = MapGeometry.load(bundle: .main)

    static func load(bundle: Bundle) -> MapGeometry {
        var geometry = MapGeometry.empty
        if let coast: CoastFile = decode("samara-coast", bundle: bundle) {
            geometry.mainland = coast.mainland.map(points(_:))
            geometry.islands = coast.islands.map(points(_:))
        }
        if let reefs: ReefFile = decode("samara-reefs-est", bundle: bundle) {
            geometry.reefLines = reefs.lines.map(points(_:))
            geometry.reefLoops = reefs.loops.map(points(_:))
        }
        return geometry
    }

    private struct CoastFile: Decodable {
        var mainland: [[[Double]]]
        var islands: [[[Double]]]
    }

    private struct ReefFile: Decodable {
        var lines: [[[Double]]]
        var loops: [[[Double]]]
    }

    private static func decode<T: Decodable>(_ name: String, bundle: Bundle) -> T? {
        guard let url = bundle.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// `[lat, lon]` pairs to points; malformed pairs are skipped.
    private static func points(_ raw: [[Double]]) -> [UILogicMap.LatLon] {
        raw.compactMap { pair in
            guard pair.count >= 2 else { return nil }
            return UILogicMap.LatLon(lat: pair[0], lon: pair[1])
        }
    }
}

/// What the map and the pin bar show for one pin in one mode.
struct MapPinState: Identifiable, Equatable {
    var id: Int
    var lat: Double
    var lon: Double
    /// "6 Car E"
    var barLabel: String
    /// Day: kJ at the hour. Week: 7-day peak. Plain: nil.
    var kj: Double?
    var glyph: UILogicMap.DumpGlyph
    /// "7.8 kJ"
    var chipText: String
    /// "Pin 6, Carrillo east end, 7.8 kilojoules, shore dump at 4 PM"
    var spoken: String
    /// History filter: neutral dot, no chip.
    var isPlain: Bool
}

enum MapPinStates {
    static func make(mode: BeachMapMode, pins: [PinVM]) -> [MapPinState] {
        pins.map { state(for: $0, mode: mode) }
    }

    static func state(for pin: PinVM, mode: BeachMapMode) -> MapPinState {
        switch mode {
        case .day(let day, hour: let hour):
            let pinDay = day.pin(pin.id)
            let kj = pinDay.hour(hour).kj
            let dumpHours = (0..<24).filter { pinDay.dumps(at: $0) }
            return MapPinState(
                id: pin.id, lat: pin.lat, lon: pin.lon, barLabel: pin.barLabel, kj: kj,
                glyph: UILogicMap.dayDumpGlyph(dumpHours: dumpHours, hour: hour),
                chipText: UILogicMap.chipText(kj: kj),
                spoken: UILogicMap.pinSpokenLabel(id: pin.id, name: pin.name, kj: kj,
                                                  context: .day(hour: hour, dumpHours: dumpHours)),
                isPlain: false
            )
        case .week(let days):
            // Same aggregates as BeachSnapshot.weekPeakKj / weekDumpHours, over the days passed in.
            let kj = days.compactMap { $0.pin(pin.id).peakKj }.max()
            let dumps = days.reduce(0) { $0 + $1.pin(pin.id).dumpHours }
            return MapPinState(
                id: pin.id, lat: pin.lat, lon: pin.lon, barLabel: pin.barLabel, kj: kj,
                glyph: UILogicMap.weekDumpGlyph(weekDumpHours: dumps),
                chipText: UILogicMap.chipText(kj: kj),
                spoken: UILogicMap.pinSpokenLabel(id: pin.id, name: pin.name, kj: kj,
                                                  context: .week(dumpHours: dumps)),
                isPlain: false
            )
        case .plain:
            return MapPinState(
                id: pin.id, lat: pin.lat, lon: pin.lon, barLabel: pin.barLabel, kj: nil,
                glyph: .none,
                chipText: "",
                spoken: UILogicMap.pinSpokenLabel(id: pin.id, name: pin.name, kj: nil, context: .plain),
                isPlain: true
            )
        }
    }
}
