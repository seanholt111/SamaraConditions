import Foundation
import SamaraCore
import SwiftUI

/// App state for Build 5. Views read view-model values from `snapshot` (see
/// BeachConditionsAdapter.swift); nothing here exposes contract or JSON types.
@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        /// Nothing to draw yet: skeleton rows at the exact row heights.
        case loading
        case loaded
        /// First launch offline: "No cached forecast — connect to refresh" + Retry.
        case empty
    }

    enum Section: String { case today, week }

    enum WeekTab: String, CaseIterable {
        case waves, heat, rainUV

        var title: String {
            switch self {
            case .waves: return "Waves"
            case .heat: return "Heat"
            case .rainUV: return "Rain · UV"
            }
        }

        /// Launch-argument and accessibility-identifier slug.
        var slug: String {
            switch self {
            case .waves: return "waves"
            case .heat: return "heat"
            case .rainUV: return "rain-uv"
            }
        }

        /// Week scrub snap: 3-hour blocks on Waves (matches the 8 bars), hourly elsewhere.
        var scrubStepHours: Int { self == .waves ? 3 : 1 }
    }

    /// Shared Week scrub: one hairline across all seven rows.
    struct WeekScrub: Equatable {
        /// Index of the touched row (0 = first day of the week); gets the full readout pill.
        var row: Int
        /// Clock hour under the hairline, already snapped for the current tab.
        var hour: Int
    }

    /// What a new field note is about. Presented as a sheet item.
    struct NoteContext: Identifiable, Equatable {
        var dayID: String
        var hour: Int
        var pinID: Int
        var id: String { "\(dayID)-\(hour)-\(pinID)" }
    }

    enum SyncTone: Equatable { case normal, stale, offline, forecast, hindcast }

    /// PLACEHOLDER: the real staleness threshold is not decided yet. Keep it this one constant.
    static let staleThreshold: TimeInterval = 3 * 60 * 60

    @Published var phase: Phase = .loading
    @Published private(set) var snapshot: BeachSnapshot?
    @Published var offline = false
    @Published var section: Section = .today
    @Published var weekTab: WeekTab = .waves {
        didSet { if weekTab != oldValue { clearWeekScrub(.tabChanged) } }
    }
    @Published var selectedPinID: Int = AppModel.defaultPinID {
        didSet { if !uiTesting { UserDefaults.standard.set(selectedPinID, forKey: "selectedPinID") } }
    }
    /// nil = today.
    @Published private(set) var selectedDayID: String?
    /// Day scrub, single source of truth. nil = now on Today, 12 on Forecast / Hindcast.
    @Published var scrubHour: Int?
    @Published var weekScrub: WeekScrub?
    /// Set / keep / clear rule for `weekScrub` (UILogicWeekScrubRule). Not published: it only
    /// decides whether a row-gesture event may still write the scrub.
    private(set) var weekScrubGate = UILogicWeekScrubRule.Gate()
    @Published var showSources = false
    @Published var showHistory = false
    @Published var noteContext: NoteContext?
    @Published var selectedAlert: AlertVM?
    @Published var now = Date()
    /// Set by `-dynamic-type ax3` for deterministic screenshots; nil = follow the system.
    @Published var dynamicTypeOverride: DynamicTypeSize?

    static let defaultPinID = 6

    private var provider: BeachConditionsProviding
    private(set) var uiTesting = false
    private var fixedNow = false
    private var clock: Timer?
    private var lastRefresh: Date?

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        provider = PublishedBeachProvider(
            cacheDirectory: base.appendingPathComponent("SamaraConditions", isDirectory: true)
        )
        let saved = UserDefaults.standard.integer(forKey: "selectedPinID")
        if (1...6).contains(saved) { selectedPinID = saved }
        applyLaunchArguments()
    }

    // MARK: Loading

    /// Offline cache first, then a fresh fetch. Called when the app opens.
    func boot() async {
        if uiTesting { return }
        startClock()
        if let cached = provider.cached() {
            snapshot = withTideFallback(cached)
            phase = .loaded
            offline = true
        } else {
            phase = .loading
        }
        await refresh()
    }

    /// Fetch the published files. Called on open, on return to the foreground, and by Retry.
    func refresh() async {
        if uiTesting { return }
        if !fixedNow { now = Date() }
        do {
            let fresh = try await provider.refresh()
            snapshot = withTideFallback(fresh)
            phase = .loaded
            offline = false
            lastRefresh = Date()
        } catch {
            offline = true
            phase = snapshot == nil ? .empty : .loaded
        }
    }

    /// Foreground refresh. Skips when a fetch just succeeded (boot already fetched on open).
    func refreshOnForeground() async {
        if uiTesting || phase == .loading { return }
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < 60 { return }
        await refresh()
    }

    private func startClock() {
        guard !fixedNow, clock == nil else { return }
        clock = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date() }
        }
    }

    // MARK: Derived values the screens read

    var pins: [PinVM] { snapshot?.pins ?? [] }

    var selectedPin: PinVM? { snapshot?.pin(selectedPinID) ?? snapshot?.pins.first }

    var todayID: String { DayLabels.id(now) }

    /// The seven day chips / Week rows.
    var week: [DayVM] { snapshot?.week(now: now) ?? [] }

    /// The day the Day screen shows.
    var currentDay: DayVM? {
        guard let snapshot else { return nil }
        // Rule: UILogicHistory.shownDayID. The chosen day is kept across reloads while it exists.
        let available: [String] = snapshot.days.map { $0.id } + snapshot.history.map { $0.id }
        let shown: String? = UILogicHistory.shownDayID(
            selected: selectedDayID, available: available, today: todayID, fallback: snapshot.days.first?.id
        )
        guard let shown else { return nil }
        return snapshot.day(id: shown)
    }

    func kind(of day: DayVM) -> DayKind {
        if day.id == todayID { return .today }
        return day.id < todayID ? .hindcast : .forecast
    }

    var currentKind: DayKind { currentDay.map(kind(of:)) ?? .today }

    /// Clock hour of `now` in Costa Rica.
    var nowHour: Int { Int(DayLabels.hour(of: now)) }

    /// Fractional clock hour of `now`, for the gold now pinstripe (Today only).
    var nowFractionalHour: Double { DayLabels.hour(of: now) }

    /// The hour every Day readout, the map glow, the dump glyphs, the pips and the wind pill use.
    var effectiveHour: Int {
        if let scrubHour { return min(max(scrubHour, 0), 23) }
        return currentKind == .today ? nowHour : 12
    }

    var isStale: Bool {
        guard let snapshot else { return false }
        return now.timeIntervalSince(snapshot.generatedAt) > AppModel.staleThreshold
    }

    /// Header pill: "↻ 10:15a", "↻ 10:15a · stale", "Offline · 10:15a", "Forecast",
    /// "Hindcast · Fri 1 Jan".
    var syncPill: (text: String, tone: SyncTone) {
        guard let snapshot, let day = currentDay else { return ("↻", .normal) }
        switch kind(of: day) {
        case .forecast:
            return ("Forecast", .forecast)
        case .hindcast:
            return ("Hindcast · \(day.pillDate)", .hindcast)
        case .today:
            let clock = CostaRica.clock(snapshot.generatedAt)
            if offline { return ("Offline · \(clock)", .offline) }
            if isStale { return ("↻ \(clock) · stale", .stale) }
            return ("↻ \(clock)", .normal)
        }
    }

    /// "Sat 2–Fri 8"
    var weekSpan: String {
        guard let first = week.first, let last = week.last else { return "" }
        return "\(first.chipLong)–\(last.chipLong)"
    }

    /// `Example data` badge for a layer (rule: `BeachSnapshot.isExample`). Pass the day a Day
    /// plot draws; nil = the Week rows / History header.
    func isExample(_ layer: DataLayer, pin: Int? = nil, day: DayVM? = nil) -> Bool {
        snapshot?.isExample(layer, pin: pin, day: day) ?? false
    }

    /// Partial-feed rule: gray out Energy and Break with "Wave feed unavailable".
    var waveFeedDown: Bool { !(snapshot?.feeds.marineOK ?? true) }

    // MARK: Navigation and scrub rules (spec section 5)

    /// Day strip tap. Resets the scrub so a 4:00p scrub is never carried silently onto another day.
    func selectDay(_ id: String) {
        selectedDayID = id == todayID ? nil : id
        scrubHour = nil
        section = .today
    }

    /// Week row tap. Keeps the selected beach and carries the tapped hour
    /// (`hour == nil` when the day label was tapped: now on Today, default elsewhere).
    func openDayFromWeek(_ id: String, hour: Int?) {
        selectedDayID = id == todayID ? nil : id
        scrubHour = hour
        clearWeekScrub(.openDay)
        section = .today
    }

    /// Clears the Week scrub and starts a new gate generation, so a row touch that began before
    /// this clear (e.g. on the tab that just left the screen) can no longer write the scrub.
    func clearWeekScrub(_ event: UILogicWeekScrubRule.Event = .emptyTap) {
        _ = weekScrubGate.apply(event)
        if weekScrub != nil { weekScrub = nil }
    }

    /// A Week row drag. `token` is `weekScrubGate.token` captured when the touch went down.
    func scrubWeek(row: Int, hour: Int, token: Int) {
        guard weekScrubGate.apply(.touchScrub(token: token)) == .set else { return }
        let next = WeekScrub(row: row, hour: hour)
        if weekScrub != next { weekScrub = next }
    }

    /// History calendar / quick-jump tap: the Day screen in hindcast mode.
    func openHindcast(_ id: String) {
        selectedDayID = id == todayID ? nil : id
        scrubHour = nil
        showHistory = false
        section = .today
    }

    /// `Today` button on a past day, and the `Today` segment.
    func goToday() {
        selectedDayID = nil
        scrubHour = nil
        section = .today
    }

    func showWeek() {
        if selectedDayID != nil, currentKind == .hindcast { selectedDayID = nil }
        section = .week
    }

    /// `✎ Note` and `+ Add field note`: the note is about the day, hour and beach on screen.
    func startNote() {
        guard let day = currentDay, let pin = selectedPin else { return }
        let hour: Int
        if section == .week, let weekScrub, week.indices.contains(weekScrub.row) {
            noteContext = NoteContext(dayID: week[weekScrub.row].id, hour: weekScrub.hour, pinID: pin.id)
            return
        } else if section == .week {
            noteContext = NoteContext(dayID: todayID, hour: nowHour, pinID: pin.id)
            return
        } else {
            hour = effectiveHour
        }
        noteContext = NoteContext(dayID: day.id, hour: hour, pinID: pin.id)
    }

    // MARK: Tide fallback (partial feed)

    /// If the tide feed failed, fill tide heights and H/L marks from the bundled NOAA Puntarenas
    /// table so the tide curve still draws. The contract's `bay.tide_ft` and `table_ft` are the
    /// same Puntarenas table (ft MLLW, unscaled), so the fallback uses no scale either.
    private func withTideFallback(_ snapshot: BeachSnapshot) -> BeachSnapshot {
        guard !snapshot.feeds.tidesOK else { return snapshot }
        let extrema = loadBundledTides()
        guard extrema.count >= 2 else { return snapshot }
        var copy = snapshot
        copy.days = copy.days.map { fillTides($0, extrema: extrema) }
        return copy
    }

    private func fillTides(_ day: DayVM, extrema: [TideExtremum]) -> DayVM {
        var day = day
        for hour in 0..<24 where day.bay.indices.contains(hour) {
            let time = day.start.addingTimeInterval(Double(hour) * 3600)
            day.bay[hour].tideFt = TideMath.height(at: time, extrema: extrema)
        }
        let end = day.start.addingTimeInterval(24 * 3600)
        day.tides = extrema
            .filter { $0.time >= day.start && $0.time < end }
            .map { TideMarkVM(isHigh: $0.isHigh, hour: DayLabels.hour(of: $0.time), ft: $0.feet) }
        return day
    }

    private func loadBundledTides() -> [TideExtremum] {
        guard let url = Bundle.main.url(forResource: "tides-puntarenas-2026-2027", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let bundle = try? JSONDecoder().decode(TideBundleFile.self, from: data) else { return [] }
        return bundle.extrema()
    }

    // MARK: Launch arguments (UI tests and screenshots)
    //
    //   -use-fixture                 bundled fixtures, no network
    //   -fixture <resource>          another bundled forecast fixture (implies -use-fixture)
    //   -now <ISO-8601>              fix the clock, e.g. 2027-01-02T10:15:00-06:00
    //   -screen today|week|history|note|sources
    //   -week-tab waves|heat|rain-uv
    //   -day <yyyy-MM-dd>            a forecast day or a past (hindcast) day
    //   -pin <1…6>
    //   -scrub-hour <0…23>           Day scrub
    //   -week-scrub <row>:<hour>     Week scrub, row 0…6 is the touched row
    //   -ui-state fresh|loading|empty|stale|offline|imn|marine-down|tides-down|validated
    //   -dynamic-type ax3            force the accessibility layout (also: ax1…ax5, default)
    private func applyLaunchArguments() {
        let args = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
            return args[index + 1]
        }
        if let raw = value("-now") {
            let parser = ISO8601DateFormatter()
            parser.formatOptions = [.withInternetDateTime]
            if let date = parser.date(from: raw) {
                now = date
                fixedNow = true
            }
        }
        switch value("-dynamic-type") {
        case "ax1": dynamicTypeOverride = .accessibility1
        case "ax2": dynamicTypeOverride = .accessibility2
        case "ax3": dynamicTypeOverride = .accessibility3
        case "ax4": dynamicTypeOverride = .accessibility4
        case "ax5": dynamicTypeOverride = .accessibility5
        case "default": dynamicTypeOverride = .large
        default: break
        }
        let state = value("-ui-state")
        let fixtureName = value("-fixture")
        guard args.contains("-use-fixture") || state != nil || fixtureName != nil else { return }
        uiTesting = true
        // Deterministic: ignore a pin saved by manual use of this simulator.
        selectedPinID = AppModel.defaultPinID
        if let raw = value("-pin"), let pin = Int(raw), (1...6).contains(pin) { selectedPinID = pin }
        if let raw = value("-week-tab"), let tab = WeekTab.allCases.first(where: { $0.slug == raw }) { weekTab = tab }
        var fixture = FixtureBeachProvider()
        if let fixtureName { fixture.forecastResource = fixtureName }
        provider = fixture
        guard var loaded = fixture.cached() else {
            phase = .empty
            return
        }
        switch state ?? "fresh" {
        case "loading":
            phase = .loading
            applyScreen(value("-screen"))
            return
        case "empty":
            phase = .empty
            offline = true
            applyScreen(value("-screen"))
            return
        case "stale":
            loaded.generatedAt = now.addingTimeInterval(-(AppModel.staleThreshold + 15 * 60))
        case "offline":
            offline = true
        case "imn":
            loaded.alerts = [AlertVM(
                title: "EXAMPLE High surf, Puntarenas",
                summary: "Example official notice for the layout. A real alert uses the IMN title and text, unchanged.",
                url: "https://www.imn.ac.cr/"
            )]
        case "marine-down":
            loaded.feeds.marineOK = false
        case "tides-down":
            loaded.feeds.tidesOK = false
            loaded.days = loaded.days.map { day in
                var day = day
                day.tides = []
                for hour in day.bay.indices { day.bay[hour].tideFt = nil }
                return day
            }
        case "validated":
            // Proves the badge rule: the fixture values treated as real published data (all
            // `sources` ok, every day complete) show no Example data badge anywhere.
            loaded.isFixture = false
        default:
            break
        }
        snapshot = withTideFallback(loaded)
        phase = .loaded
        if let raw = value("-day"), loaded.day(id: raw) != nil {
            selectedDayID = raw == todayID ? nil : raw
        }
        if let raw = value("-scrub-hour"), let hour = Int(raw), (0...23).contains(hour) { scrubHour = hour }
        if let raw = value("-week-scrub") {
            let parts = raw.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2, (0...6).contains(parts[0]), (0...23).contains(parts[1]) {
                weekScrub = WeekScrub(row: parts[0], hour: parts[1])
            }
        }
        applyScreen(value("-screen"))
    }

    private func applyScreen(_ screen: String?) {
        switch screen {
        case "week": section = .week
        case "history": showHistory = true
        case "note": startNote()
        case "sources": showSources = true
        default: break
        }
    }
}
