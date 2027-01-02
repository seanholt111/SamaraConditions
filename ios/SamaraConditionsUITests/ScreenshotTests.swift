import XCTest

// Build 5 screenshot targets. Each test launches, waits for its anchor and attaches one
// full-screen PNG (XCTAttachment, lifetime .keepAlways) named "<NN>-<criterion>-<device class>",
// device class = "iphone17" (window ≥ 390 pt wide) or "se", plus "-ax3" when launched with
// -dynamic-type ax3. The Mac picks the simulator (iPhone 17 or iPhone SE) by destination and runs
// this class (SHOTS_CLASS = SamaraConditionsUITests/ScreenshotTests) on each; names never collide.
// Every launch also passes: -use-fixture -now 2027-01-02T10:15:00-06:00
//
// | Acceptance criterion (spec §13)      | Test                          | Attachment stem           | Launch arguments                                   |
// |--------------------------------------|-------------------------------|---------------------------|----------------------------------------------------|
// | 1 Day default (17 / SE)              | test01DayDefault              | 01-day-default            | (none)                                             |
// | 2 Day scrubbed 4:00p                 | test02DayScrub4p              | 02-day-scrub-4p           | -pin 6 -scrub-hour 16                              |
// | 2 Day scrubbed 10:00a                | test03DayScrub10a             | 03-day-scrub-10a          | -pin 6 -scrub-hour 10                              |
// | 3 Day Forecast Mon 4                 | test04DayForecastMon4         | 04-day-forecast-mon4      | -day 2027-01-04                                    |
// | 9 Hindcast Jan 1 + field note        | test05DayHindcastJan1         | 05-day-hindcast-jan1      | -seed-note 1 -day 2027-01-01 -pin 6                |
// | 9 Hindcast Dec 31                    | test06DayHindcastDec31        | 06-day-hindcast-dec31     | -day 2026-12-31 -pin 2                             |
// | 6 Week Waves                         | test07WeekWaves               | 07-week-waves             | -screen week -pin 6                                |
// | 7 Week Waves scrubbed 3:00p          | test08WeekWavesScrub          | 08-week-waves-scrub       | -screen week -pin 6 -week-scrub 0:15               |
// | 6 Week Heat                          | test09WeekHeat                | 09-week-heat              | -screen week -week-tab heat                        |
// | 7 Week Heat scrubbed 4:00p           | test10WeekHeatScrub           | 10-week-heat-scrub        | -screen week -week-tab heat -week-scrub 0:16       |
// | 6 Week Rain · UV                     | test11WeekRainUV              | 11-week-rainuv            | -screen week -week-tab rain-uv                     |
// | 7 Week Rain · UV scrubbed 4:00p      | test12WeekRainUVScrub         | 12-week-rainuv-scrub      | -screen week -week-tab rain-uv -week-scrub 0:16    |
// | 9 History sheet                      | test13History                 | 13-history                | -screen history                                    |
// | 9 Field note composer                | test14FieldNote               | 14-note                   | -screen note                                       |
// | §1 Sources & info                    | test15Sources                 | 15-sources                | -screen sources                                    |
// | §11 Loading skeleton                 | test16StateLoading            | 16-state-loading          | -ui-state loading                                  |
// | §11 Empty / first launch offline     | test17StateEmpty              | 17-state-empty            | -ui-state empty                                    |
// | §11 Stale feed                       | test18StateStale              | 18-state-stale            | -ui-state stale                                    |
// | §11 Offline cache                    | test19StateOffline            | 19-state-offline          | -ui-state offline                                  |
// | §11 IMN alert (no layout jump)       | test20StateIMN                | 20-state-imn              | -ui-state imn                                      |
// | §11 Wave feed down                   | test21StateMarineDown         | 21-state-marine-down      | -ui-state marine-down                              |
// | §11 Tide feed down (bundled tide)    | test22StateTidesDown          | 22-state-tides-down       | -ui-state tides-down                               |
// | §11 Validated (no Example data)      | test23StateValidated          | 23-state-validated        | -ui-state validated                                |
// | 5 SE AX3 Day (top)                   | test24DayAX3                  | 24-day-default(-ax3)      | -dynamic-type ax3                                  |
// | 5 SE AX3 Day scrolled to plots       | test25DayAX3Scrolled          | 25-day-scrolled(-ax3)     | -dynamic-type ax3 -pin 6 -scrub-hour 16, swipe up  |
// | 6/8 Week Waves AX3                   | test26WeekWavesAX3            | 26-week-waves(-ax3)       | -dynamic-type ax3 -screen week -pin 6              |
// | 7/8 Week Waves AX3 scrubbed          | test27WeekWavesScrubAX3       | 27-week-waves-scrub(-ax3) | -dynamic-type ax3 -screen week -pin 6 -week-scrub 0:15 |
// | 9 History AX3                        | test28HistoryAX3              | 28-history(-ax3)          | -dynamic-type ax3 -screen history                  |
// | 2 Day scrub 8:00p, off-scale kJ cap | test29DayScrub8pClampCap      | 29-day-scrub-8p-cap       | -pin 6 -scrub-hour 20 (▲ 31 kJ cap, true readout)  |
// | Info · i sheet (About & Guides)      | test30InfoSheet               | 30-info-sheet             | -screen sources                                    |
// | Info · Waves explainer (top)         | test31InfoWaves               | 31-info-waves             | -screen sources, tap Waves card                    |
// | Info · Waves explainer, part 7       | test32InfoWavesChecked        | 32-info-waves-checked     | -screen sources, tap Waves card, swipe to part 7   |
// | Info · Heat (WBGT) explainer (top)   | test33InfoHeat                | 33-info-heat              | -screen sources, tap Heat card                     |
// | Info · i sheet AX3                   | test34InfoSheetAX3            | 34-info-sheet(-ax3)       | -dynamic-type ax3 -screen sources                  |
//
// Criterion 4 (SE) and criterion 8 (units) are covered by running tests 01–29 on the SE simulator
// (names end "-se" / "-se-ax3"); their hard checks live in DayUITests / StatesUITests.
final class ScreenshotTests: SamaraUITestCase {
    private let ax3 = ["-dynamic-type", "ax3"]

    /// Launch, wait (softly) for the anchor, optionally scroll until `scrollTo` is on screen,
    /// attach the screenshot, then fail if the anchor never appeared. The PNG is attached
    /// either way so a broken screen is still visible in the screenshots folder.
    @MainActor
    private func capture(_ name: String, _ args: [String], anchor: String, scrollTo: String? = nil) {
        let app = launch(args)
        let found = app.node(anchor).waitForExistence(timeout: Fx.timeout)
        if let scrollTo {
            let target = app.node(scrollTo)
            var swipes = 0
            while !(target.exists && target.isHittable) && swipes < 8 {
                app.swipeUp()
                swipes += 1
            }
        }
        shot(app, name)
        XCTAssertTrue(found, "\(name): anchor '\(anchor)' never appeared (screenshot still attached)")
    }

    @MainActor
    func test01DayDefault() {
        capture("01-day-default", [], anchor: "plot-break")
    }

    @MainActor
    func test02DayScrub4p() {
        capture("02-day-scrub-4p", ["-pin", "6", "-scrub-hour", "16"], anchor: "dump-glyph-6")
    }

    @MainActor
    func test03DayScrub10a() {
        capture("03-day-scrub-10a", ["-pin", "6", "-scrub-hour", "10"], anchor: "dump-ring-6")
    }

    @MainActor
    func test04DayForecastMon4() {
        capture("04-day-forecast-mon4", ["-day", "2027-01-04"], anchor: "plot-break")
    }

    @MainActor
    func test05DayHindcastJan1() {
        capture("05-day-hindcast-jan1", ["-seed-note", "1", "-day", "2027-01-01", "-pin", "6"], anchor: "hindcast-note")
    }

    @MainActor
    func test06DayHindcastDec31() {
        capture("06-day-hindcast-dec31", ["-day", "2026-12-31", "-pin", "2"], anchor: "hindcast-today")
    }

    @MainActor
    func test07WeekWaves() {
        capture("07-week-waves", ["-screen", "week", "-pin", "6"], anchor: "week-row-6")
    }

    @MainActor
    func test08WeekWavesScrub() {
        capture("08-week-waves-scrub", ["-screen", "week", "-pin", "6", "-week-scrub", "0:15"], anchor: "week-time-chip")
    }

    @MainActor
    func test09WeekHeat() {
        capture("09-week-heat", ["-screen", "week", "-week-tab", "heat"], anchor: "week-row-6")
    }

    @MainActor
    func test10WeekHeatScrub() {
        capture("10-week-heat-scrub", ["-screen", "week", "-week-tab", "heat", "-week-scrub", "0:16"], anchor: "week-time-chip")
    }

    @MainActor
    func test11WeekRainUV() {
        capture("11-week-rainuv", ["-screen", "week", "-week-tab", "rain-uv"], anchor: "week-row-6")
    }

    @MainActor
    func test12WeekRainUVScrub() {
        capture("12-week-rainuv-scrub", ["-screen", "week", "-week-tab", "rain-uv", "-week-scrub", "0:16"], anchor: "week-time-chip")
    }

    @MainActor
    func test13History() {
        capture("13-history", ["-screen", "history"], anchor: "history-sheet")
    }

    @MainActor
    func test14FieldNote() {
        capture("14-note", ["-screen", "note"], anchor: "note-sheet")
    }

    @MainActor
    func test15Sources() {
        capture("15-sources", ["-screen", "sources"], anchor: "sources-sheet")
    }

    @MainActor
    func test16StateLoading() {
        capture("16-state-loading", ["-ui-state", "loading"], anchor: "skeleton")
    }

    @MainActor
    func test17StateEmpty() {
        capture("17-state-empty", ["-ui-state", "empty"], anchor: "empty-state")
    }

    @MainActor
    func test18StateStale() {
        capture("18-state-stale", ["-ui-state", "stale"], anchor: "plot-break")
    }

    @MainActor
    func test19StateOffline() {
        capture("19-state-offline", ["-ui-state", "offline"], anchor: "plot-break")
    }

    @MainActor
    func test20StateIMN() {
        capture("20-state-imn", ["-ui-state", "imn"], anchor: "imn-banner")
    }

    @MainActor
    func test21StateMarineDown() {
        capture("21-state-marine-down", ["-ui-state", "marine-down"], anchor: "wave-feed-unavailable")
    }

    @MainActor
    func test22StateTidesDown() {
        capture("22-state-tides-down", ["-ui-state", "tides-down"], anchor: "plot-break")
    }

    @MainActor
    func test23StateValidated() {
        capture("23-state-validated", ["-ui-state", "validated"], anchor: "plot-break")
    }

    @MainActor
    func test24DayAX3() {
        capture("24-day-default", ax3, anchor: "beach-map")
    }

    @MainActor
    func test25DayAX3Scrolled() {
        capture("25-day-scrolled", ax3 + ["-pin", "6", "-scrub-hour", "16"], anchor: "title", scrollTo: "time-axis")
    }

    @MainActor
    func test26WeekWavesAX3() {
        capture("26-week-waves", ax3 + ["-screen", "week", "-pin", "6"], anchor: "week-row-0")
    }

    @MainActor
    func test27WeekWavesScrubAX3() {
        capture("27-week-waves-scrub", ax3 + ["-screen", "week", "-pin", "6", "-week-scrub", "0:15"], anchor: "week-time-chip")
    }

    @MainActor
    func test28HistoryAX3() {
        capture("28-history", ax3 + ["-screen", "history"], anchor: "history-sheet")
    }

    @MainActor
    func test29DayScrub8pClampCap() {
        capture("29-day-scrub-8p-cap", ["-pin", "6", "-scrub-hour", "20"], anchor: "plot-energy")
    }

    // MARK: Info (i sheet explainers)

    /// Open the i sheet, tap a hero card, wait for the explainer, optionally swipe until
    /// `scrollTo` is on screen, then attach the screenshot (attached even if a step failed).
    @MainActor
    private func captureExplainer(_ name: String, card: String, anchor: String, scrollTo: String? = nil) {
        let app = launch(["-screen", "sources"])
        let cardElement = app.node(card)
        var found = false
        if cardElement.waitForExistence(timeout: Fx.timeout) {
            cardElement.tap()
            found = app.node(anchor).waitForExistence(timeout: Fx.timeout)
        }
        if found, let scrollTo {
            let target = app.node(scrollTo)
            var swipes = 0
            while !(target.exists && target.isHittable) && swipes < 12 {
                app.swipeUp()
                swipes += 1
            }
        }
        shot(app, name)
        XCTAssertTrue(found, "\(name): '\(card)' → '\(anchor)' never appeared (screenshot still attached)")
    }

    @MainActor
    func test30InfoSheet() {
        capture("30-info-sheet", ["-screen", "sources"], anchor: "info-reference-card")
    }

    @MainActor
    func test31InfoWaves() {
        captureExplainer("31-info-waves", card: "info-waves-card", anchor: "explainer-waves")
    }

    @MainActor
    func test32InfoWavesChecked() {
        captureExplainer("32-info-waves-checked", card: "info-waves-card", anchor: "explainer-waves", scrollTo: "explainer-waves-7-jan1")
    }

    @MainActor
    func test33InfoHeat() {
        captureExplainer("33-info-heat", card: "info-heat-card", anchor: "explainer-heat")
    }

    @MainActor
    func test34InfoSheetAX3() {
        capture("34-info-sheet", ax3 + ["-screen", "sources"], anchor: "info-waves-card")
    }
}
