// BeachConditionsAdapter.swift
//
// Thin view-model / adapter layer between the data contract and every view (Job B, loop 5.01b).
//
// Views read ONLY the value types in this file (`BeachSnapshot`, `DayVM`, `PinVM`, …). They never
// see JSON or contract types. Merging with Job A (loop 5.01c) is:
//   1. delete ConditionsV2Shim.swift,
//   2. re-point `BeachSnapshotBuilder.build` at Job A's SamaraCore contract types,
//   3. set `PublishedBeachProvider.conditionsURL` / `historyURL` to the files Job A publishes,
//   4. drop the bundled fixtures from the production fallback once the real history is verified.
// No view changes.

import Foundation
import SamaraCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - View-model value types

enum BreakerKind: String, Equatable, CaseIterable {
    case spilling, plunging, shoreDump
    /// Spec Rev 2: neutral slate hatched bar, label "surging". No warning hue.
    case surging
    /// Spec Rev 2: no breaking waves. No bar, a thin tick on the 0 ft line; readout "flat".
    case flat

    /// Short readout / legend word. Descriptive physics names only; no judgment words.
    var word: String {
        switch self {
        case .spilling: return "spill"
        case .plunging: return "plunge"
        case .shoreDump: return "dump"
        case .surging: return "surging"
        case .flat: return "flat"
        }
    }

    /// Readout form: "▲ dump" for shore dump, otherwise the plain word.
    var readoutWord: String { self == .shoreDump ? "▲ dump" : word }

    var spoken: String {
        switch self {
        case .spilling: return "spilling"
        case .plunging: return "plunging"
        case .shoreDump: return "shore dump"
        case .surging: return "surging"
        case .flat: return "flat, no breaking waves"
        }
    }

    /// Ordering used when several hours are merged into one 3-hour bar: the bar takes the
    /// highest-ranked type seen in the block, so a shore-dump hour is never averaged away.
    var rank: Int {
        switch self {
        case .flat: return 0
        case .spilling: return 1
        case .surging: return 2
        case .plunging: return 3
        case .shoreDump: return 4
        }
    }

    /// Contract string, as posted in field-note snapshots.
    var contract: String {
        switch self {
        case .spilling: return "spilling"
        case .plunging: return "plunging"
        case .shoreDump: return "shore_dump"
        case .surging: return "surging"
        case .flat: return "flat"
        }
    }

    init?(contract: String?) {
        switch contract {
        case "spilling": self = .spilling
        case "plunging": self = .plunging
        case "shore_dump", "shoreDump": self = .shoreDump
        case "surging": self = .surging
        case "flat": self = .flat
        default: return nil
        }
    }
}

struct PinVM: Identifiable, Equatable {
    var id: Int
    /// "Carrillo east end"
    var name: String
    /// "Car E"
    var shortName: String
    var lat: Double
    var lon: Double

    /// "6 Car E"
    var barLabel: String { "\(id) \(shortName)" }
}

/// One pin, one clock hour. Any field may be missing (partial feed).
struct PinHourVM: Equatable {
    var kj: Double?
    var breakP10: Double?
    var breakP50: Double?
    var breakP90: Double?
    var breaker: BreakerKind?

    static let empty = PinHourVM(kj: nil, breakP10: nil, breakP50: nil, breakP90: nil, breaker: nil)
}

/// Bay-wide values for one clock hour.
struct BayHourVM: Equatable {
    var tideFt: Double?
    var windKmh: Double?
    var windGustKmh: Double?
    var windFromDeg: Double?
    var uv: Double?
    var cloudPct: Double?
    var rainProbPct: Double?
    var rainMm: Double?
    var wbgtSunC: Double?
    var wbgtShadeC: Double?

    static let empty = BayHourVM(
        tideFt: nil, windKmh: nil, windGustKmh: nil, windFromDeg: nil, uv: nil,
        cloudPct: nil, rainProbPct: nil, rainMm: nil, wbgtSunC: nil, wbgtShadeC: nil
    )
}

struct TideMarkVM: Equatable, Identifiable {
    var isHigh: Bool
    /// Fractional hour of the day, 0..<24.
    var hour: Double
    var ft: Double

    var id: String { "\(isHigh ? "H" : "L")\(hour)" }
    /// "H 9:29a"
    var label: String { "\(isHigh ? "H" : "L") \(UILogicUnits.clock(fractionalHour: hour))" }
    /// "Low tide 3:27 PM"
    var spoken: String { "\(isHigh ? "High" : "Low") tide \(UILogicUnits.spokenClock(fractionalHour: hour))" }
}

/// A span of the day in fractional hours.
struct HourSpanVM: Equatable {
    var start: Double
    var end: Double

    /// "6:15–8:30a"
    var text: String { UILogicUnits.clockRange(startHour: start, endHour: end) }
    /// "6:15 to 8:30 AM"
    var spoken: String {
        "\(UILogicUnits.spokenClock(fractionalHour: start)) to \(UILogicUnits.spokenClock(fractionalHour: end))"
    }
}

struct PinDayVM: Equatable {
    var pinID: Int
    /// Daylight (06:00–18:00) peak and minimum.
    var peakKj: Double?
    var minKj: Double?
    var dumpHours: Int
    /// Always 24 entries, index = clock hour.
    var hours: [PinHourVM]

    func hour(_ index: Int) -> PinHourVM {
        hours.indices.contains(index) ? hours[index] : .empty
    }

    func dumps(at hour: Int) -> Bool { self.hour(hour).breaker == .shoreDump }
}

/// One 3-hour bar on the Week Waves rows.
struct WeekBlockVM: Equatable {
    /// 0, 3, … 21
    var startHour: Int
    var breakFt: Double?
    var breaker: BreakerKind?
    var kj: Double?
}

struct DayVM: Identifiable, Equatable {
    /// "2027-01-02" in America/Costa_Rica.
    var id: String
    /// Local midnight.
    var start: Date
    var sunriseHour: Double
    var sunsetHour: Double
    /// Always 24 entries, index = clock hour.
    var bay: [BayHourVM]
    var pins: [Int: PinDayVM]
    var tides: [TideMarkVM]
    /// Daylight spans where sun WBGT is under `BeachSnapshotBuilder.coolWindowSunWBGT`.
    var coolWindows: [HourSpanVM]
    /// True when the hourly arrays came from the hindcast history file.
    var isHistory: Bool

    func bayHour(_ index: Int) -> BayHourVM {
        bay.indices.contains(index) ? bay[index] : .empty
    }

    func pin(_ id: Int) -> PinDayVM {
        pins[id] ?? PinDayVM(pinID: id, peakKj: nil, minKj: nil, dumpHours: 0,
                             hours: Array(repeating: .empty, count: 24))
    }

    /// "Sat 2"
    var chipLong: String { DayLabels.format(start, "EEE d") }
    /// "S 2"
    var chipShort: String { "\(DayLabels.format(start, "EEEEE")) \(DayLabels.format(start, "d"))" }
    /// "Fri 1 Jan"
    var pillDate: String { DayLabels.format(start, "EEE d MMM") }
    /// "Saturday January 2"
    var spoken: String { DayLabels.format(start, "EEEE MMMM d") }
    /// Day of month, "2".
    var dayNumber: String { DayLabels.format(start, "d") }

    /// Eight 3-hour bars for the Week Waves row: mean break distance, mean kJ, and the
    /// highest-ranked breaker type seen in the block.
    func blocks3h(pin id: Int) -> [WeekBlockVM] {
        let day = pin(id)
        return stride(from: 0, to: 24, by: 3).map { start in
            let slice = (start..<(start + 3)).map { day.hour($0) }
            let feet = slice.compactMap(\.breakP50)
            let energy = slice.compactMap(\.kj)
            let breaker = slice.compactMap(\.breaker).max { $0.rank < $1.rank }
            return WeekBlockVM(
                startHour: start,
                breakFt: feet.isEmpty ? nil : feet.reduce(0, +) / Double(feet.count),
                breaker: breaker,
                kj: energy.isEmpty ? nil : energy.reduce(0, +) / Double(energy.count)
            )
        }
    }

    var peakUV: (value: Double, hour: Int)? {
        var best: (Double, Int)?
        for (index, hour) in bay.enumerated() {
            guard let uv = hour.uv else { continue }
            if best == nil || uv > best!.0 { best = (uv, index) }
        }
        return best.map { (value: $0.0, hour: $0.1) }
    }

    var peakSunWBGT: Double? { bay.compactMap(\.wbgtSunC).max() }
    var peakCloudPct: Double? { bay.compactMap(\.cloudPct).max() }
    var peakRainProbPct: Double? { bay.compactMap(\.rainProbPct).max() }
}

enum DayKind: Equatable { case today, forecast, hindcast }

struct AlertVM: Identifiable, Equatable {
    var title: String
    var summary: String
    var url: String
    var id: String { title }
}

struct FeedsVM: Equatable {
    var forecastOK: Bool
    var marineOK: Bool
    var tidesOK: Bool
    var imnOK: Bool
}

/// A drawn layer that may be fed by unvalidated data. Each one shows the `Example data`
/// badge on its own while `BeachSnapshot.isExample` says so.
enum DataLayer: CaseIterable {
    case cloudsRainUV, wbgt, energy, breakTide, map, wind, history

    /// Contract validation keys this layer depends on (normalised: lowercase, no underscores).
    var fieldKeys: [String] {
        switch self {
        case .cloudsRainUV: return ["cloudrain", "uvindex"]
        case .wbgt: return ["wbgt"]
        case .energy: return ["kj"]
        case .breakTide: return ["breakft", "breakertype", "tide"]
        case .map: return ["kj", "breakertype"]
        case .wind: return ["wind"]
        case .history: return ["history", "kj"]
        }
    }

    /// Layers whose values are modeled per pin, so the pin's own flag also counts.
    var isPerPin: Bool {
        switch self {
        case .energy, .breakTide, .map, .history: return true
        case .cloudsRainUV, .wbgt, .wind: return false
        }
    }
}

/// Everything the screens draw, as plain values.
struct BeachSnapshot: Equatable {
    var generatedAt: Date
    var pins: [PinVM]
    /// Forecast-file days (today and later), oldest first.
    var days: [DayVM]
    /// Hindcast days from Dec 5 2026, oldest first.
    var history: [DayVM]
    var alerts: [AlertVM]
    var feeds: FeedsVM
    /// Normalised field keys the data marks "validated".
    var validatedFields: Set<String>
    var validatedPins: Set<Int>
    /// False while History is read from the bundled fixture.
    var historyValidated: Bool

    func pin(_ id: Int) -> PinVM? { pins.first { $0.id == id } }

    /// Looks in the forecast days first, then the hindcast history.
    func day(id: String) -> DayVM? {
        days.first { $0.id == id } ?? history.first { $0.id == id }
    }

    /// Seven consecutive days starting on the day that contains `now`. Days the file does not
    /// cover are left out.
    func week(now: Date) -> [DayVM] {
        (0..<7).compactMap { offset in
            let id = DayLabels.id(CostaRica.dayOffset(offset, from: now))
            return days.first { $0.id == id }
        }
    }

    /// Past days for the History calendar: everything strictly before today, plus today if the
    /// forecast file covers it. Oldest first.
    func historyDays(now: Date) -> [DayVM] {
        let todayID = DayLabels.id(now)
        var list = history.filter { $0.id < todayID }
        if let today = days.first(where: { $0.id == todayID }) { list.append(today) }
        return list
    }

    /// `Example data` rule (spec section 11): true when any field this layer draws, or the pin
    /// it is drawn for, is not marked validated. Missing flags count as unvalidated.
    /// Pass `pin: nil` for a layer that draws every pin (the map).
    func isExample(_ layer: DataLayer, pin: Int? = nil) -> Bool {
        if layer == .history && !historyValidated { return true }
        if layer.fieldKeys.contains(where: { !validatedFields.contains($0) }) { return true }
        guard layer.isPerPin else { return false }
        if let pin { return !validatedPins.contains(pin) }
        return pins.contains { !validatedPins.contains($0.id) }
    }

    // MARK: Week aggregates (map in Week mode)

    func weekPeakKj(pin: Int, now: Date) -> Double? {
        week(now: now).compactMap { $0.pin(pin).peakKj }.max()
    }

    func weekDumpHours(pin: Int, now: Date) -> Int {
        week(now: now).reduce(0) { $0 + $1.pin(pin).dumpHours }
    }

    /// Daytime wind range over the week: (from-direction of the strongest hour, min, max) km/h.
    func weekWind(now: Date) -> (fromDeg: Double, minKmh: Double, maxKmh: Double)? {
        var speeds: [Double] = []
        var strongest: (Double, Double)?
        for day in week(now: now) {
            for (index, hour) in day.bay.enumerated() {
                guard Double(index) >= day.sunriseHour, Double(index) <= day.sunsetHour,
                      let speed = hour.windKmh else { continue }
                speeds.append(speed)
                if let from = hour.windFromDeg, strongest == nil || speed > strongest!.0 {
                    strongest = (speed, from)
                }
            }
        }
        guard let low = speeds.min(), let high = speeds.max(), let strongest else { return nil }
        return (fromDeg: strongest.1, minKmh: low, maxKmh: high)
    }
}

// MARK: - Labels

enum DayLabels {
    /// One formatter per pattern; building a DateFormatter for every hour of every day is slow.
    private static var formatters: [String: DateFormatter] = [:]
    private static let lock = NSLock()

    private static func formatter(_ pattern: String) -> DateFormatter {
        lock.lock()
        defer { lock.unlock() }
        if let cached = formatters[pattern] { return cached }
        let formatter = DateFormatter()
        formatter.calendar = CostaRica.calendar
        formatter.timeZone = CostaRica.zone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = pattern
        formatters[pattern] = formatter
        return formatter
    }

    static func format(_ date: Date, _ pattern: String) -> String {
        formatter(pattern).string(from: date)
    }

    /// "2027-01-02"
    static func id(_ date: Date) -> String { format(date, "yyyy-MM-dd") }

    static func date(id: String) -> Date? {
        formatter("yyyy-MM-dd").date(from: id)
    }

    /// Fractional hour of the Costa Rica day.
    static func hour(of date: Date) -> Double {
        let parts = CostaRica.calendar.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }
}

// MARK: - Provider protocol

/// The one seam between data and UI. Swap the implementation at merge; views do not change.
protocol BeachConditionsProviding {
    /// Offline cache (or bundled fixture), read synchronously on boot.
    func cached() -> BeachSnapshot?
    /// Fetch the published files. Throws when the conditions file cannot be fetched or read.
    func refresh() async throws -> BeachSnapshot
}

// MARK: - Contract → view-model mapping (the only code that touches V2… types)

enum BeachSnapshotBuilder {
    /// Sun WBGT under this is drawn as a "cool window". Same 27.9 °C line the shipped app's
    /// beach window already uses (see the Sources sheet); not a new threshold.
    static let coolWindowSunWBGT = 27.9

    static func build(conditions: V2ConditionsFile, history: V2HistoryFile?, historyValidated: Bool) -> BeachSnapshot {
        let fileTides = conditions.tides
        let days = conditions.days
            .map { day(from: $0, fileTides: fileTides, isHistory: false) }
            .sorted { $0.id < $1.id }
        let past = (history?.history ?? [])
            .map { day(from: $0, fileTides: fileTides, isHistory: true) }
            .sorted { $0.id < $1.id }
        var fields = Set<String>()
        for (key, value) in conditions.validation?.fields ?? [:] where value == "validated" {
            fields.insert(normalise(key))
        }
        if let history, historyValidated {
            for (key, value) in history.validation?.fields ?? [:] where value == "validated" {
                fields.insert(normalise(key))
            }
        }
        var pins = Set<Int>()
        for (key, value) in conditions.validation?.pins ?? [:] where value == "validated" {
            if let id = Int(key) { pins.insert(id) }
        }
        return BeachSnapshot(
            generatedAt: conditions.generatedAt,
            pins: conditions.pins
                .map { PinVM(id: $0.id, name: $0.name, shortName: $0.shortName, lat: $0.lat, lon: $0.lon) }
                .sorted { $0.id < $1.id },
            days: days,
            history: past,
            alerts: (conditions.alerts ?? []).map { AlertVM(title: $0.title, summary: $0.summary, url: $0.url) },
            feeds: FeedsVM(
                forecastOK: conditions.feeds.forecast.ok,
                marineOK: conditions.feeds.marine.ok,
                tidesOK: conditions.feeds.tides.ok,
                imnOK: conditions.feeds.imn.ok
            ),
            validatedFields: fields,
            validatedPins: pins,
            historyValidated: historyValidated && fields.contains("history")
        )
    }

    /// "uv_index" and "uvIndex" both become "uvindex" (JSONDecoder may camel-case dictionary keys).
    static func normalise(_ key: String) -> String {
        key.replacingOccurrences(of: "_", with: "").lowercased()
    }

    static func day(from raw: V2Day, fileTides: [V2TidePoint], isHistory: Bool) -> DayVM {
        let start = DayLabels.date(id: raw.date) ?? CostaRica.startOfDay(raw.sunrise)
        var bay = Array(repeating: BayHourVM.empty, count: 24)
        for hour in raw.hourly {
            guard DayLabels.id(hour.time) == raw.date else { continue }
            let index = Int(DayLabels.hour(of: hour.time))
            guard bay.indices.contains(index) else { continue }
            bay[index] = BayHourVM(
                tideFt: hour.tideFt, windKmh: hour.windKmh, windGustKmh: hour.windGustKmh,
                windFromDeg: hour.windFromDeg, uv: hour.uvIndex, cloudPct: hour.cloudPct,
                rainProbPct: hour.rainProbPct, rainMm: hour.rainMm,
                wbgtSunC: hour.wbgtSunC, wbgtShadeC: hour.wbgtShadeC
            )
        }
        var pins: [Int: PinDayVM] = [:]
        for pin in raw.pins {
            var hours = pin.hourly.prefix(24).map {
                PinHourVM(kj: $0.kj, breakP10: $0.breakFtP10, breakP50: $0.breakFtP50,
                          breakP90: $0.breakFtP90, breaker: BreakerKind(contract: $0.breakerType))
            }
            while hours.count < 24 { hours.append(.empty) }
            // Spec Rev 2: every "peak" is the DAYLIGHT peak (06:00–18:00), so a night-time
            // value never sets the day's number. Derived from the hourly rows when present;
            // the file's own peak/min are only a fallback.
            let daylight = UILogicKjScale.daylightRange(hours.map(\.kj))
            pins[pin.id] = PinDayVM(
                pinID: pin.id,
                peakKj: daylight?.max ?? pin.peakKj,
                minKj: daylight?.min ?? pin.minKj,
                dumpHours: pin.dumpHours ?? hours.filter { $0.breaker == .shoreDump }.count,
                hours: Array(hours)
            )
        }
        let sunrise = DayLabels.hour(of: raw.sunrise)
        let sunset = DayLabels.hour(of: raw.sunset)
        let marks = (raw.tides ?? fileTides)
            .filter { DayLabels.id($0.time) == raw.date }
            .sorted { $0.time < $1.time }
            .map { TideMarkVM(isHigh: $0.type == "H", hour: DayLabels.hour(of: $0.time), ft: $0.ft) }
        return DayVM(
            id: raw.date,
            start: start,
            sunriseHour: sunrise,
            sunsetHour: sunset,
            bay: bay,
            pins: pins,
            tides: marks,
            coolWindows: coolWindows(bay: bay, sunrise: sunrise, sunset: sunset),
            isHistory: isHistory
        )
    }

    /// Daylight spans where the hourly sun WBGT line sits under the cool-window line.
    /// Crossings are linear between hourly values, rounded to 5 minutes.
    static func coolWindows(bay: [BayHourVM], sunrise: Double, sunset: Double) -> [HourSpanVM] {
        let level = coolWindowSunWBGT
        var spans: [HourSpanVM] = []
        var open: Double?
        func close(_ end: Double) {
            guard let begin = open else { return }
            open = nil
            let start = max(begin, sunrise)
            let finish = min(end, sunset)
            guard finish - start >= 0.25 else { return }
            spans.append(HourSpanVM(start: round5(start), end: round5(finish)))
        }
        for index in 0..<24 {
            guard let value = bay[index].wbgtSunC else { close(Double(index)); continue }
            if value < level, open == nil { open = Double(index) }
            guard index < 23, let next = bay[index + 1].wbgtSunC else { continue }
            if (value - level) * (next - level) < 0 {
                let cross = Double(index) + (level - value) / (next - value)
                if value < level { close(cross) } else { open = cross }
            }
        }
        close(24)
        return spans
    }

    private static func round5(_ hour: Double) -> Double {
        (hour * 12).rounded() / 12
    }
}

// MARK: - Providers

/// Bundled fixtures. Used for UI tests / screenshots (`-use-fixture`). Every value in the
/// fixtures is flagged unvalidated, so every layer shows `Example data`.
struct FixtureBeachProvider: BeachConditionsProviding {
    static let conditionsResource = "beaches-v2.fixture"
    static let historyResource = "beaches-history.fixture"

    var conditionsResource = FixtureBeachProvider.conditionsResource
    var historyResource = FixtureBeachProvider.historyResource
    var bundle: Bundle = .main

    static func bundledHistory(_ name: String = historyResource, bundle: Bundle = .main) -> V2HistoryFile? {
        guard let url = bundle.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? V2JSON.history(data)
    }

    func cached() -> BeachSnapshot? {
        guard let url = bundle.url(forResource: conditionsResource, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? V2JSON.conditions(data) else { return nil }
        let history = FixtureBeachProvider.bundledHistory(historyResource, bundle: bundle)
        return BeachSnapshotBuilder.build(conditions: file, history: history, historyValidated: false)
    }

    func refresh() async throws -> BeachSnapshot {
        guard let snapshot = cached() else { throw URLError(.fileDoesNotExist) }
        return snapshot
    }
}

/// Phone-side fetch of the published files, with an offline cache. Does no modeling.
struct PublishedBeachProvider: BeachConditionsProviding {
    /// MERGE (5.01c): confirm these against the file names Job A's pipeline publishes.
    static let conditionsURL = URL(string: "https://seanholt111.github.io/SamaraConditions/beaches.json")!
    static let historyURL = URL(string: "https://seanholt111.github.io/SamaraConditions/history/beaches-history.json")!

    var cacheDirectory: URL
    var session: URLSession = .shared

    private var conditionsCache: URL { cacheDirectory.appendingPathComponent("beaches.json") }
    private var historyCache: URL { cacheDirectory.appendingPathComponent("beaches-history.json") }

    func cached() -> BeachSnapshot? {
        guard let data = try? Data(contentsOf: conditionsCache),
              let file = try? V2JSON.conditions(data) else { return nil }
        return snapshot(file, historyData: try? Data(contentsOf: historyCache))
    }

    func refresh() async throws -> BeachSnapshot {
        let data = try await fetch(PublishedBeachProvider.conditionsURL)
        let file = try V2JSON.conditions(data)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try data.write(to: conditionsCache, options: .atomic)
        // History is optional: a failed history fetch never blanks the screen.
        var historyData = try? Data(contentsOf: historyCache)
        if let fresh = try? await fetch(PublishedBeachProvider.historyURL), (try? V2JSON.history(fresh)) != nil {
            try? fresh.write(to: historyCache, options: .atomic)
            historyData = fresh
        }
        return snapshot(file, historyData: historyData)
    }

    /// Published history when present; otherwise the bundled history fixture, which stays
    /// flagged `Example data` until Job A's backfill is merged and verified.
    private func snapshot(_ file: V2ConditionsFile, historyData: Data?) -> BeachSnapshot {
        if let historyData, let history = try? V2JSON.history(historyData) {
            return BeachSnapshotBuilder.build(conditions: file, history: history, historyValidated: true)
        }
        return BeachSnapshotBuilder.build(
            conditions: file, history: FixtureBeachProvider.bundledHistory(), historyValidated: false
        )
    }

    private func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
