import XCTest

/// Spec sections 10–11 and criterion 8 (units): Example data badges, loading / empty / stale /
/// offline / IMN / partial-feed states, the no-layout-jump rule, Sources, and units everywhere.
final class StatesUITests: SamaraUITestCase {
    // MARK: Example data badges

    // Each Day plot row is ONE accessibility element (children ignored), so the badge inside a
    // plot header is not its own element: the row label ends "Example data." instead. The map's
    // badge and the Week Heat / Rain header badges are visible `example-badge` elements; the
    // Week Waves legend combines its children, so its label carries "Example data".

    @MainActor
    func testFreshShowsExampleBadges() {
        let app = launchDay(["-ui-state", "fresh"])
        for id in Fx.plots {
            let plot = waitFor(app, id)
            XCTAssertTrue(plot.label.contains("Example data"), "unvalidated fixture: \(id) label '\(plot.label)' must say Example data")
        }
        let badge = waitFor(app, "example-badge")
        XCTAssertGreaterThanOrEqual(app.nodes("example-badge").count, 1, "the map shows an Example data badge")
        XCTAssertTrue(badge.label.contains("Example data"), "badge reads Example data")
    }

    @MainActor
    func testFreshWeekAndHistoryShowExampleBadges() {
        let app = launchWeek(["-ui-state", "fresh"])
        XCTAssertTrue(waitFor(app, "example-badge").exists, "Week Waves (map) shows Example data")
        let legend = waitFor(app, "week-legend")
        XCTAssertTrue(legend.label.contains("Example data"), "Waves legend '\(legend.label)' must say Example data")
        waitFor(app, "week-tab-heat").tap()
        waitFor(app, "week-row-0")
        XCTAssertTrue(waitFor(app, "example-badge").exists, "Week Heat shows Example data")
        waitFor(app, "week-tab-rain-uv").tap()
        waitFor(app, "week-row-0")
        XCTAssertTrue(waitFor(app, "example-badge").exists, "Week Rain · UV shows Example data")
        waitFor(app, "week-history-button").tap()
        waitFor(app, "history-sheet")
        XCTAssertTrue(waitFor(app, "example-badge").exists, "History shows Example data")
    }

    @MainActor
    func testValidatedShowsNoBadges() {
        let app = launchDay(["-ui-state", "validated"])
        waitFor(app, "plot-break")
        settle()
        for id in Fx.plots {
            let plot = waitFor(app, id)
            XCTAssertFalse(plot.label.contains("Example data"), "validated data: \(id) label '\(plot.label)' must not say Example data")
        }
        XCTAssertEqual(app.nodes("example-badge").count, 0, "validated data: no Example data badge on Day")
        waitFor(app, "section-week").tap()
        waitFor(app, "week-row-0")
        settle()
        XCTAssertEqual(app.nodes("example-badge").count, 0, "validated data: no Example data badge on Week Waves")
        let legend = waitFor(app, "week-legend")
        XCTAssertFalse(legend.label.contains("Example data"), "validated data: Waves legend '\(legend.label)'")
        for tab in ["heat", "rain-uv"] {
            waitFor(app, "week-tab-\(tab)").tap()
            waitFor(app, "week-row-0")
            settle()
            XCTAssertEqual(app.nodes("example-badge").count, 0, "validated data: no Example data badge on Week \(tab)")
        }
    }

    // MARK: States

    @MainActor
    func testLoadingSkeletonKeepsSourcesReachable() {
        let app = launch(["-ui-state", "loading"])
        waitFor(app, "skeleton")
        let sources = waitFor(app, "sources-button")
        XCTAssertTrue(sources.isHittable, "i stays reachable while loading")
        assertNoBannedStrings(app)
    }

    @MainActor
    func testEmptyStateRetryAndSources() {
        let app = launch(["-ui-state", "empty"])
        let empty = waitFor(app, "empty-state")
        let message = "No cached forecast — connect to refresh"
        let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", message)).firstMatch
        XCTAssertTrue(text.exists || empty.label.contains(message), "empty state must say '\(message)'")
        waitFor(app, "retry-button")
        let sources = waitFor(app, "sources-button")
        XCTAssertTrue(sources.isHittable, "i stays reachable when empty")
        sources.tap()
        waitFor(app, "sources-sheet")
    }

    @MainActor
    func testStaleSyncPill() {
        let app = launchDay(["-ui-state", "stale"])
        let pill = app.node("sync-pill")
        XCTAssertTrue(
            waitUntil(NSPredicate(format: "label CONTAINS %@", "stale"), pill),
            "stale pill '\(pill.label)' should read like ↻ 7:00a · stale"
        )
        XCTAssertTrue(pill.label.hasPrefix("↻"), "stale pill '\(pill.label)'")
    }

    @MainActor
    func testOfflineSyncPill() {
        let app = launchDay(["-ui-state", "offline"])
        let pill = app.node("sync-pill")
        XCTAssertTrue(waitLabel(pill, beginsWith: "Offline ·"), "offline pill '\(pill.label)'")
        XCTAssertEqual(pill.label, "Offline · 10:15a")
        waitFor(app, "plot-break")
    }

    @MainActor
    func testIMNBanner() {
        let app = launchDay(["-ui-state", "imn"])
        let banner = waitFor(app, "imn-banner")
        XCTAssertTrue(banner.label.contains("IMN"), "banner label '\(banner.label)'")
        assertNoBannedStrings(app)
    }

    @MainActor
    func testIdleIMNSlot() {
        let app = launchDay(["-ui-state", "fresh"])
        let slot = waitFor(app, "imn-slot")
        XCTAssertTrue(slot.label.contains("IMN"), "idle slot reads IMN, got '\(slot.label)'")
        XCTAssertFalse(app.node("imn-banner").exists, "no banner without an alert")
        XCTAssertEqual(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "No active alerts")).count, 0,
            "idle slot must not say No active alerts"
        )
    }

    @MainActor
    private func frame(of id: String, state: String) -> CGRect {
        let app = launchDay(["-ui-state", state])
        let element = waitFor(app, id)
        settle(0.5)
        return element.frame
    }

    @MainActor
    func testIMNBannerDoesNotMoveTheMap() {
        let fresh = frame(of: "beach-map", state: "fresh")
        let imn = frame(of: "beach-map", state: "imn")
        XCTAssertEqual(fresh.minY, imn.minY, accuracy: 0.5, "the IMN banner must not push the map (no layout jump)")
    }

    @MainActor
    func testMarineDownDoesNotMovePlots() {
        let fresh = frame(of: "plot-clouds", state: "fresh")
        let down = frame(of: "plot-clouds", state: "marine-down")
        XCTAssertEqual(fresh.minY, down.minY, accuracy: 0.5, "wave-feed failure must not move the plots")
    }

    @MainActor
    func testMarineDownGraysWavesOnly() {
        let app = launchDay(["-ui-state", "marine-down"])
        waitFor(app, "wave-feed-unavailable")
        let clouds = waitFor(app, "plot-clouds").stringValue
        XCTAssertFalse(clouds.isEmpty, "Clouds/UV still renders")
        XCTAssertTrue(clouds.contains("%"), "clouds readout '\(clouds)'")
        XCTAssertTrue(waitFor(app, "plot-wbgt").stringValue.contains("°C"), "WBGT still renders")
        waitFor(app, "plot-energy")
        waitFor(app, "plot-break")
        waitFor(app, "title")
    }

    @MainActor
    func testTidesDownFallsBackToBundledTide() {
        let app = launchDay(["-ui-state", "tides-down"])
        let breakPlot = waitFor(app, "plot-break")
        XCTAssertTrue(breakPlot.stringValue.contains("tide"), "bundled tide fallback: readout '\(breakPlot.stringValue)'")
    }

    // MARK: Sources

    @MainActor
    func testSourcesSheetCreditsOpenMeteo() {
        let app = launch(["-screen", "sources"])
        waitFor(app, "sources-sheet")
        let credit = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Open-Meteo")).firstMatch
        XCTAssertTrue(credit.waitForExistence(timeout: Fx.timeout), "Sources names Open-Meteo")
    }

    @MainActor
    func testSourcesButtonOpensSheet() {
        let app = launchDay()
        waitFor(app, "sources-button").tap()
        waitFor(app, "sources-sheet")
    }

    // MARK: Units (criterion 8)

    @MainActor
    private func assertDayUnits(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let spoken = [
            "plot-clouds": ["percent", "UV index"], "plot-wbgt": ["degrees Celsius"],
            "plot-energy": ["kilojoules"], "plot-break": ["feet"],
        ]
        let written = [
            "plot-clouds": ["%", "UV"], "plot-wbgt": ["°C"],
            "plot-energy": ["kJ"], "plot-break": ["ft", "tide"],
        ]
        for id in Fx.plots {
            let plot = waitFor(app, id, file: file, line: line)
            for unit in spoken[id] ?? [] {
                XCTAssertTrue(plot.label.contains(unit), "\(id) label '\(plot.label)' must speak \(unit)", file: file, line: line)
            }
            for unit in written[id] ?? [] {
                XCTAssertTrue(plot.stringValue.contains(unit), "\(id) value '\(plot.stringValue)' must show \(unit)", file: file, line: line)
            }
        }
        let wbgt = app.node("plot-wbgt").stringValue
        XCTAssertTrue(matches(wbgt, "°C / -?[0-9]+\\.[0-9]°C"), "WBGT readout '\(wbgt)' needs °C on each value", file: file, line: line)
        let energy = app.node("plot-energy").stringValue
        XCTAssertTrue(matches(energy, "^[0-9]+\\.[0-9] kJ$"), "energy readout '\(energy)'", file: file, line: line)
        let clouds = app.node("plot-clouds").stringValue
        XCTAssertTrue(matches(clouds, "[0-9]+%( · | )[0-9]+%( · | )UV [0-9]+"), "clouds readout '\(clouds)'", file: file, line: line)
    }

    @MainActor
    func testDayUnits() {
        let app = launchDay(["-pin", "6"])
        assertDayUnits(app)
        let chip = waitFor(app, "map-chip-6")
        XCTAssertTrue(matches(chip.stringValue, "^[0-9]+\\.[0-9] kJ$"), "map chip value '\(chip.stringValue)' must read like 3.9 kJ")
        XCTAssertTrue(matches(chip.label, "^[0-9]+(\\.[0-9])? kilojoules$"), "map chip label '\(chip.label)' must speak kilojoules")
        let legend = waitFor(app, "map-legend")
        XCTAssertTrue(legend.label.contains("kilojoules"), "map legend label '\(legend.label)'")
        let wind = waitFor(app, "wind-pill").labelAndValue
        XCTAssertTrue(wind.contains("km/h") || wind.contains("kilometers per hour"), "wind pill '\(wind)'")
        waitFor(app, "time-axis")
    }

    @MainActor
    func testDayUnitsAtAX3() {
        let app = launchDay(["-pin", "6", "-dynamic-type", "ax3"])
        assertDayUnits(app)
    }

    @MainActor
    func testForecastUnits() {
        let app = launchDay(["-pin", "6", "-day", "2027-01-05", "-scrub-hour", "16"])
        assertDayUnits(app)
    }
}
