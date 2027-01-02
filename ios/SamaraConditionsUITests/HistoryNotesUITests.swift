import XCTest

/// Acceptance criterion 9 (spec section 13, "History & Field Notes") plus Hindcast units.
final class HistoryNotesUITests: SamaraUITestCase {
    // MARK: History sheet

    @MainActor
    private func openHistoryFromDay(_ extra: [String] = []) -> XCUIApplication {
        let app = launchDay(extra)
        waitFor(app, "history-button").tap()
        waitFor(app, "history-sheet")
        return app
    }

    @MainActor
    func testHistoryButtonOpensCalendar() {
        let app = openHistoryFromDay()
        let sheet = app.node("history-sheet")
        for id in ["2026-12-05", "2026-12-31", "2027-01-01"] {
            let cell = app.node("history-cell-\(id)")
            XCTAssertTrue(reveal(cell, swiping: sheet), "history-cell-\(id) not reachable")
        }
        XCTAssertFalse(app.node("history-cell-2026-12-04").exists, "calendar starts Dec 5")
        let withUnits = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "history-cell-", "kilojoules"
        ))
        XCTAssertGreaterThan(withUnits.count, 0, "calendar cells must speak kilojoules")
        XCTAssertTrue(reveal(app.node("history-sparkline"), swiping: sheet), "30-day sparkline")
        XCTAssertTrue(reveal(app.node("history-jump-0"), swiping: sheet), "quick jump cards")
        assertNoBannedStrings(app)
    }

    @MainActor
    func testHistoryCloseButton() {
        let app = openHistoryFromDay()
        waitFor(app, "history-close").tap()
        XCTAssertTrue(waitGone(app.node("history-sheet")), "history-close dismisses the sheet")
        assertSyncPill(app, equals: Fx.syncToday)
    }

    @MainActor
    func testWeekHistoryButtonOpensCalendar() {
        let app = launchWeek()
        waitFor(app, "week-history-button").tap()
        waitFor(app, "history-sheet")
    }

    @MainActor
    func testScreenHistoryLaunchArgument() {
        let app = launch(["-screen", "history"])
        waitFor(app, "history-sheet")
    }

    // MARK: Hindcast

    @MainActor
    private func openHindcastFromCalendar(_ day: String) -> XCUIApplication {
        let app = openHistoryFromDay(["-pin", "6"])
        let cell = app.node("history-cell-\(day)")
        XCTAssertTrue(reveal(cell, swiping: app.node("history-sheet")), "history-cell-\(day) not reachable")
        cell.tap()
        XCTAssertTrue(waitGone(app.node("history-sheet")), "tapping a past day closes the sheet")
        let pill = waitFor(app, "sync-pill")
        XCTAssertTrue(waitLabel(pill, beginsWith: "Hindcast ·"), "sync pill '\(pill.label)' should begin 'Hindcast ·'")
        return app
    }

    @MainActor
    func testJan1CellOpensHindcast() {
        let app = openHindcastFromCalendar("2027-01-01")
        XCTAssertTrue(waitGone(app.node("beach-map")), "no map on a Hindcast day")
        waitFor(app, "add-field-note")
        waitFor(app, "hindcast-today")
        assertHindcastUnits(app)
    }

    @MainActor
    func testDec31CellOpensHindcast() {
        let app = openHindcastFromCalendar("2026-12-31")
        XCTAssertTrue(app.node("sync-pill").label.contains("31"), "pill '\(app.node("sync-pill").label)' names Dec 31")
        XCTAssertFalse(app.node("beach-map").exists, "no map on a Hindcast day")
        assertHindcastUnits(app)
    }

    @MainActor
    private func assertHindcastUnits(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let spoken = [
            "plot-clouds": "percent", "plot-wbgt": "degrees Celsius",
            "plot-energy": "kilojoules", "plot-break": "feet",
        ]
        let written = ["plot-clouds": "%", "plot-wbgt": "°C", "plot-energy": "kJ", "plot-break": "ft"]
        for id in Fx.plots {
            let plot = waitFor(app, id, file: file, line: line)
            XCTAssertTrue(plot.label.contains(spoken[id] ?? "?"), "\(id) label '\(plot.label)'", file: file, line: line)
            XCTAssertTrue(plot.stringValue.contains(written[id] ?? "?"), "\(id) value '\(plot.stringValue)'", file: file, line: line)
        }
        assertNoBannedStrings(app, file: file, line: line)
    }

    @MainActor
    func testSeededNoteShowsOnHindcast() {
        let app = launchDay(["-seed-note", "1", "-day", "2027-01-01", "-pin", "6"])
        let pill = waitFor(app, "sync-pill")
        XCTAssertTrue(waitLabel(pill, beginsWith: "Hindcast ·"), "sync pill '\(pill.label)'")
        waitFor(app, "hindcast-note")
        waitFor(app, "add-field-note")
    }

    @MainActor
    func testHindcastTodayReturnsToToday() {
        let app = launchDay(["-day", "2027-01-01"])
        waitFor(app, "hindcast-today").tap()
        assertSyncPill(app, equals: Fx.syncToday)
        waitFor(app, "beach-map")
        XCTAssertFalse(app.node("hindcast-today").exists)
    }

    // MARK: Field notes

    @MainActor
    func testNoteSendSavesOnPhone() {
        let app = launchDay(["-day", "2027-01-01", "-pin", "6"])
        let pill = waitFor(app, "sync-pill")
        XCTAssertTrue(waitLabel(pill, beginsWith: "Hindcast ·"), "sync pill '\(pill.label)'")
        XCTAssertFalse(app.node("hindcast-note").exists, "no note before sending (no -seed-note)")

        waitFor(app, "note-button").tap()
        let sheet = waitFor(app, "note-sheet")
        let text = waitFor(app, "note-text")
        text.tap()
        text.typeText("Shore break at the rocks, test note")
        waitFor(app, "note-send").tap()

        // No endpoint is configured in this build, so the sheet says it saved on the phone and
        // stays open (it never closes on a timer) until Done. The status check is one atomic
        // query, so it cannot race the element going away.
        let saved = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ AND label CONTAINS %@", "note-status", "Saved on this phone"
        )).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: Fx.timeout), "after Send, 'Saved on this phone' in note-status")
        XCTAssertTrue(sheet.exists, "the composer stays open after Send until Done")
        let done = waitFor(app, "note-cancel")
        XCTAssertEqual(done.label, "Done", "after saving, the Cancel slot reads Done")
        done.tap()
        XCTAssertTrue(waitGone(sheet), "Done closes the composer")

        // Still on the hindcast day the note was written from, with the note under the plots.
        XCTAssertTrue(waitLabel(pill, beginsWith: "Hindcast · Fri 1 Jan"), "still on Jan 1 after the note, pill '\(pill.label)'")
        XCTAssertTrue(app.node("hindcast-note").waitForExistence(timeout: Fx.timeout), "sent note shows on Jan 1")
    }

    @MainActor
    func testAddFieldNoteOpensComposer() {
        let app = launchDay(["-day", "2027-01-01"])
        waitFor(app, "add-field-note").tap()
        waitFor(app, "note-sheet")
        waitFor(app, "note-text")
        waitFor(app, "note-send")
        waitFor(app, "note-cancel").tap()
        XCTAssertTrue(waitGone(app.node("note-sheet")), "note-cancel closes the composer")
    }

    @MainActor
    func testNoteButtonOnWeek() {
        let app = launchWeek()
        waitFor(app, "note-button").tap()
        waitFor(app, "note-sheet")
    }
}
