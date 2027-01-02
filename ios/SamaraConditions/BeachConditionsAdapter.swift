// BeachConditionsAdapter.swift
//
// Thin view-model / adapter layer between the data contract and every view.
//
// Views read ONLY the value types in this file (`BeachSnapshot`, `DayVM`, `PinVM`, …). They never
// see JSON or contract types. `BeachSnapshotBuilder` is the only code that reads the contract:
//   * `BeachesFile` (SamaraCore/Beaches.swift, docs/DATA-CONTRACT-build5.md): the forecast file
//     docs/beaches.json and the history file docs/history/beaches-history.json;
//   * `UILogicOfficialNotices`: IMN alerts and the IMN feed flag from the old docs/conditions.json
//     (the new files carry no alerts).
// `PublishedBeachProvider` fetches and caches all three; `FixtureBeachProvider` reads the bundled
// example fixtures (same contract shape) for UI tests and previews.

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

    /// `breaker_type` as decoded by SamaraCore.
    init(_ type: WaveBreakerType) {
        switch type {
        case .spilling: self = .spilling
        case .plunging: self = .plunging
        case .shoreDump: self = .shoreDump
        case .surging: self = .surging
        case .flat: self = .flat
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
    /// The file's `complete` flag: all 24 hours have wave inputs and weather. False shows
    /// `Example data` on every layer drawn for this day.
    var isComplete: Bool
    /// `sources` flags of the file this day came from (forecast or history file).
    var sources: UILogicExampleData.SourceFlags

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

/// A drawn layer that shows the `Example data` badge on its own while `BeachSnapshot.isExample`
/// says so: `.cloudsRainUV, .wbgt, .energy, .breakTide, .map, .wind, .history`. The rule itself
/// (fixture / `sources` flags / incomplete day) is `UILogicExampleData` in SamaraCore.
typealias DataLayer = UILogicExampleData.Layer

/// Everything the screens draw, as plain values.
struct BeachSnapshot: Equatable {
    var generatedAt: Date
    var pins: [PinVM]
    /// Forecast-file days (today and later), oldest first.
    var days: [DayVM]
    /// Hindcast days from Dec 5 2026, oldest first.
    var history: [DayVM]
    /// IMN notices from docs/conditions.json (empty when it could not be fetched or read).
    var alerts: [AlertVM]
    var feeds: FeedsVM
    /// True when the snapshot was read from the bundled example fixture (UI tests, previews):
    /// every layer shows `Example data`.
    var isFixture: Bool
    /// `sources` flags of the forecast file.
    var sources: UILogicExampleData.SourceFlags
    /// `sources` flags of the history file; nil when no history file was fetched or cached.
    var historySources: UILogicExampleData.SourceFlags?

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

    /// `Example data` rule (see `UILogicExampleData`). Real published data is not example data;
    /// the badge shows only where the file itself marks data as not solid:
    ///   * snapshot from the bundled fixture → every layer;
    ///   * `day` given → that day's `complete == false`, or a feed of that day's own file
    ///     (forecast or history) flagged not ok / grid changed for this layer;
    ///   * no day, `.history` (History header) → the history file's `sources` flags only
    ///     (incomplete past days are marked on their own calendar cells);
    ///   * no day, any other layer (Week rows, Week map) → the forecast file's `sources` flags, or
    ///     any forecast-file day with `complete == false`.
    /// `pin` is accepted for call-site stability; the contract has no per-pin flag.
    func isExample(_ layer: DataLayer, pin: Int? = nil, day: DayVM? = nil) -> Bool {
        if let day {
            return UILogicExampleData.isExample(
                layer, fromFixture: isFixture, sources: day.sources, incompleteDay: !day.isComplete
            )
        }
        if layer == .history {
            return UILogicExampleData.isExample(
                layer, fromFixture: isFixture, sources: historySources, incompleteDay: false
            )
        }
        return UILogicExampleData.isExample(
            layer, fromFixture: isFixture, sources: sources, incompleteDay: days.contains { !$0.isComplete }
        )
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
    /// Fetch the published files. Throws only when the forecast file (docs/beaches.json) cannot
    /// be fetched or read; history and alerts are best-effort.
    func refresh() async throws -> BeachSnapshot
}

// MARK: - Contract → view-model mapping (the only code that reads `BeachesFile`)

enum BeachSnapshotBuilder {
    /// Sun WBGT under this is drawn as a "cool window". Same 27.9 °C line the shipped app's
    /// beach window already uses (see the Sources sheet); not a new threshold.
    static let coolWindowSunWBGT = 27.9

    /// Sunrise / sunset used only when the file has null for every day (the model's daylight
    /// hours, `model.daylight_hours` = [6, 18]).
    static let fallbackSunrise = 6.0
    static let fallbackSunset = 18.0

    /// - Parameters:
    ///   - forecast: docs/beaches.json (`kind` forecast).
    ///   - history: docs/history/beaches-history.json (`kind` history), nil when not available.
    ///   - notices: alerts and the IMN flag from docs/conditions.json.
    ///   - isFixture: true for the bundled example fixtures.
    static func build(
        forecast: BeachesFile,
        history: BeachesFile?,
        notices: UILogicOfficialNotices.Notices,
        isFixture: Bool
    ) -> BeachSnapshot {
        let pins: [PinVM] = forecast.pins.enumerated().map { index, pin in
            PinVM(id: pin.number ?? index + 1, name: pin.name, shortName: pin.shortName, lat: pin.lat, lon: pin.lon)
        }
        .sorted { $0.id < $1.id }
        let forecastFlags = UILogicExampleData.SourceFlags(forecast.sources)
        let historyFlags = history.map { UILogicExampleData.SourceFlags($0.sources) }
        let days = daysVM(forecast, sources: forecastFlags, isHistory: false)
        let past = history.map { daysVM($0, sources: historyFlags ?? .allSolid, isHistory: true) } ?? []
        return BeachSnapshot(
            generatedAt: forecast.generatedAt,
            pins: pins,
            days: days,
            history: past,
            alerts: notices.alerts.map { AlertVM(title: $0.title, summary: $0.summary, url: $0.url) },
            feeds: FeedsVM(
                forecastOK: forecast.sources.weather.ok,
                marineOK: forecast.sources.marine.ok,
                tidesOK: forecast.sources.tides.ok,
                imnOK: notices.imnOK
            ),
            isFixture: isFixture,
            sources: forecastFlags,
            historySources: historyFlags
        )
    }

    /// Pin key ("carrillo_east") → pin number (6).
    static func pinNumbers(_ file: BeachesFile) -> [String: Int] {
        var numbers: [String: Int] = [:]
        for (index, pin) in file.pins.enumerated() {
            numbers[pin.key] = pin.number ?? index + 1
        }
        return numbers
    }

    /// Every day of one file, oldest first.
    static func daysVM(_ file: BeachesFile, sources: UILogicExampleData.SourceFlags, isHistory: Bool) -> [DayVM] {
        let numbers = pinNumbers(file)
        // A null sunrise / sunset borrows the nearest listed one (they move by minutes a day).
        let sunrises = file.days.compactMap { $0.sunrise.map(DayLabels.hour(of:)) }
        let sunsets = file.days.compactMap { $0.sunset.map(DayLabels.hour(of:)) }
        return file.days
            .map { raw in
                day(
                    from: raw, pinNumbers: numbers, sources: sources, isHistory: isHistory,
                    fallbackSunrise: sunrises.first ?? fallbackSunrise,
                    fallbackSunset: sunsets.first ?? fallbackSunset
                )
            }
            .sorted { $0.id < $1.id }
    }

    static func day(
        from raw: BeachesFile.Day,
        pinNumbers: [String: Int],
        sources: UILogicExampleData.SourceFlags,
        isHistory: Bool,
        fallbackSunrise: Double = BeachSnapshotBuilder.fallbackSunrise,
        fallbackSunset: Double = BeachSnapshotBuilder.fallbackSunset
    ) -> DayVM {
        let start = DayLabels.date(id: raw.date)
            ?? raw.times.first.map(CostaRica.startOfDay)
            ?? Date(timeIntervalSince1970: 0)
        // Contract: every hourly array has 24 entries, index = clock hour 0–23 CR.
        let bayArrays = raw.bay
        let bay: [BayHourVM] = (0..<24).map { index in
            BayHourVM(
                tideFt: bayArrays.tideFt.value(at: index),
                windKmh: bayArrays.windKmh.value(at: index),
                windGustKmh: bayArrays.windGustKmh.value(at: index),
                windFromDeg: bayArrays.windFromDeg.value(at: index),
                uv: bayArrays.uvIndex.value(at: index),
                cloudPct: bayArrays.cloudPct.value(at: index),
                rainProbPct: bayArrays.rainProbPct.value(at: index),
                rainMm: bayArrays.rainMm.value(at: index),
                wbgtSunC: bayArrays.wbgtSunC.value(at: index),
                wbgtShadeC: bayArrays.wbgtShadeC.value(at: index)
            )
        }
        var pins: [Int: PinDayVM] = [:]
        for (key, pinDay) in raw.pins {
            guard let number = pinNumbers[key] else { continue }
            let hours: [PinHourVM] = (0..<24).map { index in
                let hour = pinDay.hour(index)
                return PinHourVM(
                    kj: hour.kj,
                    breakP10: hour.breakFtP10,
                    breakP50: hour.breakFt,
                    breakP90: hour.breakFtP90,
                    breaker: hour.breakerType.map { BreakerKind($0) }
                )
            }
            // Spec Rev 2: every "peak" is the DAYLIGHT peak (06:00–18:00), so a night-time
            // value never sets the day's number. The file's `summary.peak_kj` is the 24-hour
            // peak, so it is not used; its daylight `max_kj` / `min_kj` are only a fallback.
            let daylight = UILogicKjScale.daylightRange(hours.map(\.kj))
            pins[number] = PinDayVM(
                pinID: number,
                peakKj: daylight?.max ?? pinDay.summary.maxKj,
                minKj: daylight?.min ?? pinDay.summary.minKj,
                dumpHours: pinDay.summary.dumpHours,
                hours: hours
            )
        }
        let sunrise = raw.sunrise.map(DayLabels.hour(of:)) ?? fallbackSunrise
        let sunset = raw.sunset.map(DayLabels.hour(of:)) ?? fallbackSunset
        // H/L pills: the Puntarenas table height (`table_ft`, ft MLLW), the same scale as the
        // hourly `bay.tide_ft` curve. The file also lists the last extreme before and the first
        // after the date; only the date's own are drawn.
        let marks = raw.tideExtrema
            .filter { DayLabels.id($0.time) == raw.date }
            .sorted { $0.time < $1.time }
            .map { TideMarkVM(isHigh: $0.isHigh, hour: DayLabels.hour(of: $0.time), ft: $0.tableFt) }
        return DayVM(
            id: raw.date,
            start: start,
            sunriseHour: sunrise,
            sunsetHour: sunset,
            bay: bay,
            pins: pins,
            tides: marks,
            coolWindows: coolWindows(bay: bay, sunrise: sunrise, sunset: sunset),
            isHistory: isHistory,
            isComplete: raw.complete,
            sources: sources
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

    // MARK: Decoding (nil, never a crash, for anything that is not the expected file)

    /// A `kind: forecast` file, or nil.
    static func forecastFile(_ data: Data?) -> BeachesFile? {
        guard let data, let file = try? BeachesFile.decode(data), file.kind == .forecast else { return nil }
        return file
    }

    /// A `kind: history` file, or nil.
    static func historyFile(_ data: Data?) -> BeachesFile? {
        guard let data, let file = try? BeachesFile.decode(data), file.kind == .history else { return nil }
        return file
    }
}

// MARK: - Providers

/// Bundled example fixtures (the real contract shape, generated by
/// mac/tools/make_build5_fixtures.py). Used for UI tests / screenshots (`-use-fixture`) and
/// previews. The snapshot is marked `isFixture`, so every layer shows `Example data`.
/// No alerts are bundled; the `-ui-state imn` launch argument injects one.
struct FixtureBeachProvider: BeachConditionsProviding {
    static let forecastResource = "beaches-v2.fixture"
    static let historyResource = "beaches-history.fixture"

    var forecastResource = FixtureBeachProvider.forecastResource
    var historyResource = FixtureBeachProvider.historyResource
    var bundle: Bundle = .main

    private func load(_ name: String) -> Data? {
        guard let url = bundle.url(forResource: name, withExtension: "json") else { return nil }
        return try? Data(contentsOf: url)
    }

    func cached() -> BeachSnapshot? {
        guard let forecast = BeachSnapshotBuilder.forecastFile(load(forecastResource)) else { return nil }
        return BeachSnapshotBuilder.build(
            forecast: forecast,
            history: BeachSnapshotBuilder.historyFile(load(historyResource)),
            notices: UILogicOfficialNotices.Notices(alerts: [], imnOK: true),
            isFixture: true
        )
    }

    func refresh() async throws -> BeachSnapshot {
        guard let snapshot = cached() else { throw URLError(.fileDoesNotExist) }
        return snapshot
    }
}

/// Phone-side fetch of the published files, with an offline cache of all three. Does no modeling.
/// GitHub Pages serves the repo's docs/ folder at the site root.
///
/// * Forecast (docs/beaches.json) is required: `refresh` throws when it cannot be fetched or read,
///   and the app keeps its cached snapshot (or shows the empty state).
/// * History (docs/history/beaches-history.json) is optional: fresh, else cached, else none. With
///   none, History lists only today's forecast day. No bundled fixture is ever used here.
/// * Alerts (docs/conditions.json) are optional: fresh, else the cached alerts with the IMN feed
///   marked not ok, else no alerts and IMN not ok. Never blanks the screen.
/// A cached file that no longer decodes (written by an older build) is ignored.
struct PublishedBeachProvider: BeachConditionsProviding {
    static let forecastURL = URL(string: "https://seanholt111.github.io/SamaraConditions/beaches.json")!
    static let historyURL = URL(string: "https://seanholt111.github.io/SamaraConditions/history/beaches-history.json")!
    static let noticesURL = UILogicOfficialNotices.publishedURL

    var cacheDirectory: URL
    var session: URLSession = .shared

    private var forecastCache: URL { cacheDirectory.appendingPathComponent("beaches.json") }
    private var historyCache: URL { cacheDirectory.appendingPathComponent("beaches-history.json") }

    func cached() -> BeachSnapshot? {
        guard let forecast = BeachSnapshotBuilder.forecastFile(try? Data(contentsOf: forecastCache)) else { return nil }
        let notices = ConditionsCache.load(from: cacheDirectory).flatMap(UILogicOfficialNotices.decode) ?? .unavailable
        return BeachSnapshotBuilder.build(
            forecast: forecast,
            history: BeachSnapshotBuilder.historyFile(try? Data(contentsOf: historyCache)),
            notices: notices,
            isFixture: false
        )
    }

    func refresh() async throws -> BeachSnapshot {
        let session = self.session
        async let historyData: Data? = try? await PublishedBeachProvider.fetch(PublishedBeachProvider.historyURL, session: session)
        async let noticesData: Data? = try? await PublishedBeachProvider.fetch(PublishedBeachProvider.noticesURL, session: session)
        let data = try await PublishedBeachProvider.fetch(PublishedBeachProvider.forecastURL, session: session)
        guard let forecast = BeachSnapshotBuilder.forecastFile(data) else {
            throw URLError(.cannotDecodeContentData)
        }
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try? data.write(to: forecastCache, options: .atomic)

        var history = BeachSnapshotBuilder.historyFile(try? Data(contentsOf: historyCache))
        let freshHistory = await historyData
        if let fresh = BeachSnapshotBuilder.historyFile(freshHistory), let freshHistory {
            try? freshHistory.write(to: historyCache, options: .atomic)
            history = fresh
        }

        var notices = UILogicOfficialNotices.Notices.unavailable
        let freshNotices = await noticesData
        if let freshNotices, let fresh = UILogicOfficialNotices.decode(freshNotices) {
            try? ConditionsCache.save(freshNotices, to: cacheDirectory)
            notices = fresh
        } else if let old = ConditionsCache.load(from: cacheDirectory).flatMap(UILogicOfficialNotices.decode) {
            notices = UILogicOfficialNotices.Notices(alerts: old.alerts, imnOK: false)
        }
        return BeachSnapshotBuilder.build(forecast: forecast, history: history, notices: notices, isFixture: false)
    }

    private static func fetch(_ url: URL, session: URLSession) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
