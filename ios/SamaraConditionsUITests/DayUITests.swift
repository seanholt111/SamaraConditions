import XCTest

/// Acceptance criteria 1–5 (spec section 13): Day default, scrubbed 4:00p vs 10:00a,
/// Forecast, iPhone SE hit targets / no clip, SE AX3.
final class DayUITests: SamaraUITestCase {
    // MARK: Criterion 1 — Day default

    @MainActor
    func testDefaultHeaderStripAndTimeChip() {
        let app = launchDay()
        XCTAssertEqual(app.node("title").label, Fx.title)
        assertSyncPill(app, equals: Fx.syncToday)
        XCTAssertTrue(app.node("history-button").exists, "missing ↺ history-button on the day strip")
        for id in Fx.week {
            XCTAssertTrue(app.node("day-chip-\(id)").exists, "missing day-chip-\(id)")
        }
        XCTAssertFalse(app.node("day-chip-2027-01-01").exists, "day strip must start on Sat 2")
        XCTAssertFalse(app.node("day-chip-2027-01-09").exists, "day strip must end on Fri 8")
        XCTAssertTrue(waitSelected(app.node("day-chip-\(Fx.today)")), "today's chip should be selected")

        let chip = waitFor(app, "time-chip")
        let chipClock = chipText(chip)
        XCTAssertTrue(matches(chipClock, "^[0-9]{1,2}:00[ap]$"), "time chip '\(chipClock)' must look like 4:00p")
        XCTAssertEqual(chipClock, "10:00a", "unscrubbed Today shows the now hour")
        XCTAssertTrue(app.node("imn-slot").exists, "idle IMN slot is reserved")
        assertNoBannedStrings(app)
    }

    @MainActor
    func testDefaultFourPlotsFitWithoutScroll() {
        let app = launchDay()
        let window = app.windowFrame
        let minHeight: CGFloat = app.isCompactDevice ? 80 : 100
        var previous: CGRect?
        var previousID = ""
        for id in Fx.plots {
            let frame = waitFor(app, id).frame
            XCTAssertGreaterThanOrEqual(frame.height, minHeight, "\(id) is \(frame.height) pt tall")
            if let previous {
                XCTAssertLessThanOrEqual(previous.maxY, frame.minY + 0.5, "\(previousID) overlaps \(id)")
            }
            previous = frame
            previousID = id
        }
        let axis = waitFor(app, "time-axis")
        if let previous {
            XCTAssertLessThanOrEqual(previous.maxY, axis.frame.minY + 0.5, "plot-break overlaps time-axis")
        }
        XCTAssertLessThanOrEqual(axis.frame.maxY, window.maxY + 0.5, "time axis is below the window: Day must not scroll")
        XCTAssertTrue(axis.isHittable, "time axis should be on screen without scrolling")
    }

    // MARK: Criterion 2 — Scrubbed 4:00p vs 10:00a (pin 6, Carrillo E)

    @MainActor
    func testScrub4pmShowsDumpInLockstep() {
        let app = launchDay(["-pin", "6", "-scrub-hour", "16"])
        assertTimeChip(app, equals: "4:00p")
        XCTAssertTrue(waitFor(app, "dump-glyph-6").exists, "solid dump glyph for pin 6 at 4 PM")

        let breakValue = waitFor(app, "plot-break").stringValue
        XCTAssertTrue(breakValue.contains("dump"), "break readout '\(breakValue)' should say dump")
        XCTAssertTrue(breakValue.contains(" ft"), "break readout '\(breakValue)' needs ft")
        XCTAssertTrue(breakValue.contains("tide"), "break readout '\(breakValue)' needs the word tide")
        XCTAssertTrue(matches(breakValue, "[0-9]+–[0-9]+ ft"), "scrubbed whisker range like 22–44 ft missing from '\(breakValue)'")

        let energyValue = waitFor(app, "plot-energy").stringValue
        XCTAssertTrue(matches(energyValue, "^[0-9]+\\.[0-9] kJ$"), "energy readout '\(energyValue)'")

        let wind = waitFor(app, "wind-pill").labelAndValue
        XCTAssertTrue(
            wind.contains("km/h") || wind.contains("kilometers per hour"),
            "wind pill '\(wind)' must state km/h"
        )
        let clouds = waitFor(app, "plot-clouds").stringValue
        XCTAssertTrue(clouds.contains("UV"), "clouds readout '\(clouds)' needs UV")
        XCTAssertTrue(waitSelected(app.node("pin-6")), "pin 6 selected")
    }

    @MainActor
    func testScrub10amShowsRingNotGlyph() {
        let app = launchDay(["-pin", "6", "-scrub-hour", "10"])
        assertTimeChip(app, equals: "10:00a")
        XCTAssertTrue(waitFor(app, "dump-ring-6").exists, "dashed ring: pin 6 dumps at another hour today")
        XCTAssertFalse(app.node("dump-glyph-6").exists, "no solid dump glyph for pin 6 at 10 AM")
        let breakValue = waitFor(app, "plot-break").stringValue
        XCTAssertFalse(breakValue.contains("· dump"), "break readout '\(breakValue)' must not say dump at 10 AM")
        XCTAssertTrue(breakValue.contains(" ft") && breakValue.contains("tide"), "break readout '\(breakValue)'")
    }

    /// Rev 2: the kJ scale is fixed and clamps; the readout still shows the true value
    /// (pin 6 has a deliberate off-scale ~31 kJ at 20:00 on Jan 2, drawn as a "▲ 31 kJ" cap).
    @MainActor
    func testScrub8pmOffScaleShowsTrueValue() {
        let app = launchDay(["-pin", "6", "-scrub-hour", "20"])
        assertTimeChip(app, equals: "8:00p")
        let energy = waitFor(app, "plot-energy")
        XCTAssertTrue(matches(energy.stringValue, "^[0-9]+\\.[0-9] kJ$"), "energy readout '\(energy.stringValue)' (true value, e.g. 31.0 kJ)")
        XCTAssertTrue(energy.label.contains("kilojoules"), "energy label '\(energy.label)'")
    }

    @MainActor
    func testLiveDragOnEnergyMovesTimeChip() {
        let app = launchDay(["-pin", "6"])
        let chip = waitFor(app, "time-chip")
        let before = chip.label
        let plot = waitFor(app, "plot-energy")
        let start = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        let end = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(
            waitUntil(NSPredicate(format: "label != %@", before), chip, timeout: 5),
            "time chip stayed '\(before)' after dragging across the energy plot"
        )
        XCTAssertTrue(matches(chipText(chip), "^[0-9]{1,2}:00[ap]$"), "time chip '\(chipText(chip))'")
    }

    // MARK: Criterion 3 — Forecast (Mon 4)

    @MainActor
    func testForecastDayPillAndSelection() {
        let app = launchDay(["-day", "2027-01-04"])
        assertSyncPill(app, equals: "Forecast")
        XCTAssertTrue(waitSelected(app.node("day-chip-2027-01-04")), "Mon 4 chip selected")
        XCTAssertFalse(app.node("day-chip-\(Fx.today)").isSelected, "today's chip must not be selected")
        assertTimeChip(app, equals: "12:00p")
        XCTAssertTrue(app.node("beach-map").exists, "map shows on forecast days")
        assertNoBannedStrings(app)
    }

    @MainActor
    func testDayChipTapResetsScrub() {
        let app = launchDay(["-day", "2027-01-04", "-scrub-hour", "16"])
        assertTimeChip(app, equals: "4:00p")
        app.node("day-chip-2027-01-05").tap()
        XCTAssertTrue(waitSelected(app.node("day-chip-2027-01-05")), "Tue 5 chip selected")
        assertSyncPill(app, equals: "Forecast")
        assertTimeChip(app, equals: "12:00p")
    }

    @MainActor
    func testTodayChipReturnsToToday() {
        let app = launchDay(["-day", "2027-01-04"])
        app.node("day-chip-\(Fx.today)").tap()
        assertSyncPill(app, equals: Fx.syncToday)
        assertTimeChip(app, equals: "10:00a")
    }

    // MARK: Criterion 4 — iPhone SE (375×667)

    @MainActor
    func testSEHitTargetsAndNoClip() throws {
        let app = launchDay(["-pin", "6"])
        guard app.isCompactDevice else {
            throw XCTSkip("SE-only check; window is \(Int(app.windowFrame.width)) pt wide")
        }
        let window = app.windowFrame
        for id in Fx.plots + ["time-axis", "beach-map", "wind-pill", "map-legend", "title", "sync-pill"] {
            assertInsideWindow(waitFor(app, id), name: id, window: window)
        }
        // P1 / P2 leader-line chips and the P5 chip clear the wind pill.
        let wind = app.node("wind-pill").frame
        for pin in [1, 2, 5] {
            let chip = app.node("map-chip-\(pin)")
            if chip.exists {
                XCTAssertFalse(chip.frame.intersects(wind), "map-chip-\(pin) overlaps the wind pill")
            }
        }
        // Pins first (pin 6 is selected, so verify it last), tapping 18 pt below the centre.
        for pin in [1, 2, 3, 4, 5, 6] {
            assertHitTarget(app.node("pin-\(pin)"), name: "pin-\(pin)", fallbackOffset: 18)
        }
        // Day chips: today is selected, so verify it last; tap 18 pt above the centre.
        for id in Array(Fx.week.dropFirst()) + [Fx.today] {
            assertHitTarget(app.node("day-chip-\(id)"), name: "day-chip-\(id)", fallbackOffset: -18)
        }
    }

    // MARK: Criterion 5 — AX3

    @MainActor
    func testAX3ScrollsWithGridAndLargeTargets() {
        let app = launchDay(["-dynamic-type", "ax3"])

        for id in Fx.week {
            let chip = app.node("day-chip-\(id)")
            XCTAssertTrue(chip.exists, "missing day-chip-\(id)")
            XCTAssertGreaterThanOrEqual(chip.frame.height, 44, "day-chip-\(id) at AX3 is \(chip.frame.height) pt")
        }

        var frames: [CGRect] = []
        for pin in Fx.pins {
            let button = waitFor(app, "pin-\(pin)")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "pin-\(pin) at AX3 is \(button.frame.height) pt")
            frames.append(button.frame)
        }
        if frames.count == 6 {
            // 2 rows × 3 columns: 1 2 3 / 4 5 6.
            for (a, b) in [(0, 1), (1, 2), (3, 4), (4, 5)] {
                XCTAssertEqual(frames[a].midY, frames[b].midY, accuracy: 4, "pin-\(a + 1) and pin-\(b + 1) share a row")
                XCTAssertLessThan(frames[a].midX, frames[b].midX, "pin-\(a + 1) is left of pin-\(b + 1)")
            }
            for (a, b) in [(0, 3), (1, 4), (2, 5)] {
                XCTAssertEqual(frames[a].midX, frames[b].midX, accuracy: 4, "pin-\(a + 1) and pin-\(b + 1) share a column")
                XCTAssertGreaterThanOrEqual(frames[b].minY, frames[a].maxY - 0.5, "pin-\(b + 1) is below pin-\(a + 1)")
            }
        }

        let title = app.node("title")
        let titleBefore = title.frame.minY
        let clockBefore = chipText(waitFor(app, "time-chip"))
        let axis = app.node("time-axis")
        var swipes = 0
        while !(axis.exists && axis.isHittable) && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(axis.exists && axis.isHittable, "time axis not reachable by scrolling at AX3")
        XCTAssertLessThan(title.frame.minY, titleBefore, "Day content did not scroll at AX3")
        // Spec section 4: a vertical drag yields to the ScrollView and never scrubs.
        XCTAssertEqual(chipText(app.node("time-chip")), clockBefore, "vertical AX3 scroll moved the scrub")

        let breakValue = app.node("plot-break").stringValue
        XCTAssertTrue(breakValue.contains("tide") && breakValue.contains(" ft"), "AX3 break readout '\(breakValue)'")
        assertNoBannedStrings(app)
    }

    /// AX3 day strip scrolls horizontally, and a partial next chip peeks at the trailing edge.
    @MainActor
    func testAX3DayStripScrollsToLastDay() {
        let app = launchDay(["-dynamic-type", "ax3"])
        let window = app.windowFrame
        let first = waitFor(app, "day-chip-\(Fx.week[0])")
        let last = app.node("day-chip-\(Fx.week[Fx.week.count - 1])")
        XCTAssertTrue(last.exists, "missing last day chip")
        XCTAssertGreaterThan(last.frame.minX, window.maxX - 0.5, "at AX3 the strip should not fit all seven days")

        // Some chip must straddle the trailing edge (the peek affordance), not stop flush at it.
        let peeking = Fx.week.contains { id in
            let frame = app.node("day-chip-\(id)").frame
            return frame.minX < window.maxX - 12 && frame.maxX > window.maxX
        }
        XCTAssertTrue(peeking, "no day chip peeks past the trailing edge of the AX3 strip")

        // Drag right-to-left along the strip row (the first chip scrolls away, so use coordinates).
        let stripY = first.frame.midY
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        let from = origin.withOffset(CGVector(dx: window.maxX - 40, dy: stripY))
        let to = origin.withOffset(CGVector(dx: window.minX + 40, dy: stripY))
        var drags = 0
        while !(last.isHittable && last.frame.maxX <= window.maxX + 0.5) && drags < 4 {
            from.press(forDuration: 0.05, thenDragTo: to)
            drags += 1
        }
        XCTAssertTrue(last.isHittable, "last day chip not reachable by scrolling the AX3 strip")
        XCTAssertLessThanOrEqual(last.frame.maxX, window.maxX + 0.5, "last day chip still clipped after scrolling")
        last.tap()
        XCTAssertTrue(waitSelected(last), "tapping the scrolled-to chip selects that day")
    }
}
