import XCTest

/// Acceptance criteria 6–7 (spec section 13): Week tabs, rows, units, scrubbing, tap-to-Day.
final class WeekUITests: SamaraUITestCase {
    private let wavesCompact = "^[0-9]+\\.[0-9] kJ( · | )[0-9]+ ft$"
    private let heatReadout = "^-?[0-9]+\\.[0-9]°C( / | )-?[0-9]+\\.[0-9]°C$"
    private let rainReadout = "^[0-9]+%( · | )[0-9]+%( · | )UV [0-9]+$"

    // MARK: Criterion 6 — tabs, rows, no banned words, units, ▲ badge

    @MainActor
    func testThreeTabsOnly() {
        let app = launchWeek()
        let tabs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "week-tab-"))
        XCTAssertEqual(tabs.count, 3, "Week has exactly three tabs")
        XCTAssertTrue(app.node("week-tab-waves").label.contains("Waves"))
        XCTAssertTrue(app.node("week-tab-heat").label.contains("Heat"))
        XCTAssertTrue(app.node("week-tab-rain-uv").label.contains("UV"))
        for old in ["Cloud", "Clouds", "Sea", "Rain"] {
            XCTAssertEqual(
                app.buttons.matching(NSPredicate(format: "label == %@", old)).count, 0,
                "old Week tab '\(old)' still present"
            )
        }
        XCTAssertTrue(app.node("week-history-button").exists, "↺ History pill in the Week header")
        let span = waitFor(app, "week-span")
        XCTAssertTrue(span.label.contains("–"), "week span '\(span.label)' like Sat 2–Fri 8")
        XCTAssertTrue(app.node("week-legend").exists, "Waves legend")
        assertNoBannedStrings(app)
    }

    @MainActor
    func testSevenRowsOnEveryTab() {
        let app = launchWeek()
        for tab in Fx.weekTabs {
            let button = waitFor(app, "week-tab-\(tab)")
            button.tap()
            for row in 0..<7 {
                XCTAssertTrue(waitFor(app, "week-row-\(row)").exists, "\(tab): missing week-row-\(row)")
            }
            XCTAssertFalse(app.node("week-row-7").exists, "\(tab): only seven rows")
            assertNoBannedStrings(app)
        }
    }

    @MainActor
    func testWavesRowUnitsAndDumpBadge() {
        let app = launchWeek(["-pin", "6"])
        var valuesWithoutBadge = 0
        for row in 0..<7 {
            let element = waitFor(app, "week-row-\(row)")
            let label = element.label
            XCTAssertTrue(label.contains("kilojoules"), "row \(row) label '\(label)' must speak kilojoules")
            XCTAssertTrue(label.contains("feet"), "row \(row) label '\(label)' must speak feet")
            XCTAssertTrue(label.contains("0 to"), "row \(row) label '\(label)' needs the axis summary")
            let value = element.stringValue
            XCTAssertTrue(value.contains("kJ"), "row \(row) value '\(value)' needs kJ")
            if !value.contains("▲") { valuesWithoutBadge += 1 }
        }
        let first = app.node("week-row-0").stringValue
        XCTAssertTrue(first.contains("▲"), "Sat 2 at Carrillo E dumps: row 0 value '\(first)' needs ▲ nh")
        XCTAssertGreaterThan(valuesWithoutBadge, 0, "▲ nh must show on dump days only, not on every row")
        assertNoBannedStrings(app)
    }

    @MainActor
    func testHeatRowUnits() {
        let app = launchWeek(["-week-tab", "heat"])
        for row in 0..<7 {
            let element = waitFor(app, "week-row-\(row)")
            XCTAssertTrue(element.label.contains("degrees Celsius"), "heat row \(row) label '\(element.label)'")
            XCTAssertTrue(element.stringValue.contains("°C"), "heat row \(row) value '\(element.stringValue)'")
        }
        XCTAssertFalse(app.node("beach-map").exists, "Heat has no map")
        assertNoBannedStrings(app)
    }

    @MainActor
    func testRainUVRowUnits() {
        let app = launchWeek(["-week-tab", "rain-uv"])
        for row in 0..<7 {
            let element = waitFor(app, "week-row-\(row)")
            XCTAssertTrue(element.label.contains("percent"), "rain row \(row) label '\(element.label)'")
            XCTAssertTrue(element.label.contains("UV index"), "rain row \(row) label '\(element.label)'")
            let value = element.stringValue
            XCTAssertTrue(value.contains("%") && value.contains("UV"), "rain row \(row) value '\(value)'")
        }
        XCTAssertFalse(app.node("beach-map").exists, "Rain · UV has no map")
        assertNoBannedStrings(app)
    }

    // MARK: Criterion 7 — scrubbing

    @MainActor
    func testWavesScrubbedReadouts() {
        let app = launchWeek(["-pin", "6", "-week-scrub", "0:15"])
        let chip = waitFor(app, "week-time-chip")
        XCTAssertTrue(waitChip(chip, beginsWith: "3:00"), "week time chip '\(chipText(chip))' should begin 3:00")
        let touched = app.node("week-row-0")
        XCTAssertTrue(touched.stringValue.contains(" kJ · ") || touched.stringValue.contains(" kJ "), "touched readout '\(touched.stringValue)'")
        XCTAssertTrue(touched.stringValue.contains(" ft"), "touched readout '\(touched.stringValue)'")
        XCTAssertTrue(touched.label.contains("3 PM"), "touched row label '\(touched.label)' should speak the hour")
        XCTAssertTrue(touched.label.contains("kilojoules") && touched.label.contains("feet"), "touched row label '\(touched.label)'")
        for row in 1..<7 {
            let value = app.node("week-row-\(row)").stringValue
            XCTAssertTrue(matches(value, wavesCompact), "row \(row) compact readout '\(value)' must read like 3.7 kJ · 40 ft")
        }
        assertNoBannedStrings(app)
    }

    @MainActor
    func testHeatScrubbedReadouts() {
        let app = launchWeek(["-week-tab", "heat", "-week-scrub", "0:16"])
        let chip = waitFor(app, "week-time-chip")
        XCTAssertTrue(waitChip(chip, equals: "4:00p"), "week time chip '\(chipText(chip))'")
        for row in 0..<7 {
            let value = app.node("week-row-\(row)").stringValue
            XCTAssertTrue(matches(value, heatReadout), "heat row \(row) readout '\(value)' must read like 28.1°C / 25.6°C")
        }
    }

    @MainActor
    func testRainUVScrubbedReadouts() {
        let app = launchWeek(["-week-tab", "rain-uv", "-week-scrub", "0:16"])
        let chip = waitFor(app, "week-time-chip")
        XCTAssertTrue(waitChip(chip, equals: "4:00p"), "week time chip '\(chipText(chip))'")
        for row in 0..<7 {
            let value = app.node("week-row-\(row)").stringValue
            XCTAssertTrue(matches(value, rainReadout), "rain row \(row) readout '\(value)' must read like 26% · 0% · UV 4")
        }
    }

    @MainActor
    func testLiveDragScrubPersistsThenTabClears() {
        let app = launchWeek(["-pin", "6"])
        let chip = app.node("week-time-chip")
        XCTAssertFalse(chip.exists, "no week time chip before scrubbing")
        let row = waitFor(app, "week-row-3")
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "dragging a row creates the shared time chip")
        settle(1.5)
        XCTAssertTrue(chip.exists, "the scrub persists after release")
        XCTAssertTrue(matches(chipText(chip), "^[0-9]{1,2}:00"), "week time chip '\(chipText(chip))'")
        XCTAssertTrue(matches(app.node("week-row-3").stringValue, " kJ"), "touched row shows a readout")
        XCTAssertTrue(matches(app.node("week-row-0").stringValue, wavesCompact), "other rows show compact pills")

        app.node("week-tab-heat").tap()
        XCTAssertTrue(waitGone(chip, timeout: 5), "switching tabs clears the Week scrub")
    }

    /// AX3: the legend wraps instead of widening the Week stack, so the rows (day labels on the
    /// left) and the legend (Example data badge on the right) stay inside the screen.
    @MainActor
    func testAX3WavesFitsScreenWidth() {
        let app = launchWeek(["-pin", "6", "-dynamic-type", "ax3"])
        let screen = app.windowFrame
        let legend = waitFor(app, "week-legend")
        XCTAssertGreaterThanOrEqual(legend.frame.minX, screen.minX - 0.5, "legend clipped on the left: \(legend.frame)")
        XCTAssertLessThanOrEqual(legend.frame.maxX, screen.maxX + 0.5, "legend clipped on the right: \(legend.frame)")
        let row = waitFor(app, "week-row-0")
        XCTAssertGreaterThanOrEqual(row.frame.minX, screen.minX - 0.5, "day labels clipped on the left: \(row.frame)")
        XCTAssertLessThanOrEqual(row.frame.maxX, screen.maxX + 0.5, "row runs past the right edge: \(row.frame)")
    }

    // MARK: Criterion 7 — tap to Day

    @MainActor
    func testTapRowOpensDayAndKeepsPin() {
        let app = launchWeek(["-pin", "3"])
        waitFor(app, "week-row-2").tap()
        XCTAssertTrue(waitSelected(waitFor(app, "day-chip-2027-01-04")), "Mon 4 chip selected after tapping row 2")
        assertSyncPill(app, equals: "Forecast")
        XCTAssertTrue(waitSelected(app.node("pin-3")), "selected beach (pin 3) preserved")
    }

    @MainActor
    func testTapSat2OpensToday() {
        let app = launchWeek(["-pin", "6"])
        waitFor(app, "week-row-0").tap()
        XCTAssertTrue(waitSelected(waitFor(app, "day-chip-\(Fx.today)")), "Sat 2 chip selected after tapping row 0")
        assertSyncPill(app, equals: Fx.syncToday)
        XCTAssertTrue(waitSelected(app.node("pin-6")), "selected beach (pin 6) preserved")
    }

    @MainActor
    func testTopBarSwitchesSections() {
        let app = launchDay()
        waitFor(app, "section-week").tap()
        waitFor(app, "week-row-0")
        XCTAssertTrue(app.node("note-button").exists, "✎ Note on Week")
        XCTAssertTrue(app.node("sources-button").exists, "i on Week")
        waitFor(app, "section-today").tap()
        waitFor(app, "title")
        assertSyncPill(app, equals: Fx.syncToday)
    }
}
