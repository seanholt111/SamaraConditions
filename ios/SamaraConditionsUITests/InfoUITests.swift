import XCTest

/// `i` sheet (About & Guides) and its two explainers: structure, the final part-2 / part-7
/// numbers in the accessibility tree, spoken units, navigation back out, and the credits page.
final class InfoUITests: SamaraUITestCase {
    private let referenceRows = ["info-ref-tide", "info-ref-wind", "info-ref-reef", "info-ref-weather", "info-ref-notes"]

    /// Back button of the pushed page's navigation bar.
    @MainActor
    private func goBack(_ app: XCUIApplication, from title: String, file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.navigationBars[title]
        let back = bar.exists ? bar.buttons.element(boundBy: 0) : app.navigationBars.firstMatch.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: Fx.timeout), "no back button on '\(title)'", file: file, line: line)
        back.tap()
    }

    @MainActor
    private func assertLabel(
        _ element: XCUIElement,
        contains parts: [String],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let text = element.labelAndValue
        for part in parts {
            XCTAssertTrue(text.contains(part), "'\(part)' missing from '\(text)'", file: file, line: line)
        }
    }

    /// Any element in the tree whose label contains `text`.
    @MainActor
    private func anyLabel(_ app: XCUIApplication, contains text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    func testSheetPushesBothExplainersAndBack() {
        let app = launchDay()
        waitFor(app, "sources-button").tap()
        waitFor(app, "sources-sheet")
        XCTAssertFalse(app.node("info-sheet-title").exists, "default size keeps the nav-bar large title")

        // Navigation page: two hero cards, the reference card with five rows, the footer.
        let wavesCard = waitFor(app, "info-waves-card")
        let heatCard = waitFor(app, "info-heat-card")
        waitFor(app, "info-reference-card")
        for id in referenceRows { waitFor(app, id) }
        waitFor(app, "info-footer")
        XCTAssertGreaterThanOrEqual(wavesCard.frame.height, 44, "Waves card hit target")
        XCTAssertGreaterThanOrEqual(heatCard.frame.height, 44, "Heat card hit target")
        assertLabel(app.node("info-ref-notes"), contains: ["Saved on this phone"])
        XCTAssertFalse(app.node("info-ref-notes").label.contains("Worker"), "field notes row must not promise a Worker")
        assertLabel(app.node("info-ref-weather"), contains: ["Open-Meteo"])
        assertNoBannedStrings(app)

        // Waves explainer.
        wavesCard.tap()
        waitFor(app, "explainer-waves")
        for part in 1...7 { waitFor(app, "explainer-waves-\(part)") }
        let reef = waitFor(app, "explainer-waves-2-diagram")
        assertLabel(reef, contains: ["1.7 kilojoules", "5.3 kilojoules", "56 of 57", "31 of 39"])
        XCTAssertTrue(anyLabel(app, contains: "about 5.3 kilojoules at high tide").exists, "part 2 text carries 5.3")
        XCTAssertFalse(anyLabel(app, contains: "5.4 kilojoules").exists, "no stale 5.4 kJ")
        let dec31 = waitFor(app, "explainer-waves-7-dec31")
        assertLabel(dec31, contains: ["3.3 kilojoules", "6.6 kilojoules", "1.9 kilojoules", "81 to 127 feet", "33 to 35 kilometers per hour"])
        let jan1 = waitFor(app, "explainer-waves-7-jan1")
        assertLabel(jan1, contains: ["5.1 kilojoules", "3.7 kilojoules", "55 to 73 feet", "plunging"])
        for id in ["explainer-waves-1-diagram", "explainer-waves-3-diagram", "explainer-waves-6-diagram"] {
            XCTAssertFalse(app.node(id).label.isEmpty, "\(id) needs a VoiceOver summary")
        }
        XCTAssertFalse(anyLabel(app, contains: "confirm").exists, "no 'to be confirmed' anywhere")
        assertNoBannedStrings(app)
        goBack(app, from: "Waves")

        // Heat explainer.
        waitFor(app, "info-heat-card").tap()
        waitFor(app, "explainer-heat")
        for part in 1...4 { waitFor(app, "explainer-heat-\(part)") }
        for band in 1...5 { waitFor(app, "explainer-heat-3-band-\(band)") }
        assertLabel(app.node("explainer-heat-3-band-1"), contains: ["degrees Celsius"])
        waitFor(app, "explainer-heat-4-uv")
        XCTAssertFalse(app.node("explainer-heat-2-diagram").label.isEmpty, "sun / shade diagram summary")
        assertNoBannedStrings(app)
        goBack(app, from: "Heat (WBGT)")

        // Back on the navigation page, then Done closes the sheet.
        waitFor(app, "info-waves-card")
        waitFor(app, "sources-done").tap()
        XCTAssertTrue(waitGone(app.node("sources-sheet")), "Done closes the sheet")
        waitFor(app, "sources-button")
    }

    /// Section titles are their own static texts (they carry the header trait in the view;
    /// XCUITest cannot read traits, so this checks they exist as separate elements).
    @MainActor
    func testSectionTitlesAreSeparateElements() {
        let app = launch(["-screen", "sources"])
        waitFor(app, "info-waves-card").tap()
        waitFor(app, "explainer-waves")
        waitFor(app, "explainer-waves-headline")
        let title = waitFor(app, "explainer-waves-2-title")
        XCTAssertEqual(title.elementType, .staticText)
        XCTAssertTrue(title.label.contains("reef"), "part 2 title '\(title.label)'")
        XCTAssertTrue(app.node("explainer-waves-7-title").label.contains("checked"))
    }

    @MainActor
    func testCreditsStayReachable() {
        let app = launch(["-screen", "sources"])
        let sheet = waitFor(app, "sources-sheet")
        let link = waitFor(app, "info-credits-link")
        XCTAssertTrue(reveal(link, swiping: sheet), "credits link reachable")
        XCTAssertGreaterThanOrEqual(link.frame.height, 44, "credits link hit target")
        link.tap()
        waitFor(app, "sources-credits")
        for credit in ["CC BY 4.0", "NOAA", "Argonne", "OpenStreetMap"] {
            XCTAssertTrue(anyLabel(app, contains: credit).waitForExistence(timeout: Fx.timeout), "credit '\(credit)' missing")
        }
        XCTAssertFalse(anyLabel(app, contains: "placeholder").exists, "Example data sentence reworded")
        goBack(app, from: "Sources & credits")
        waitFor(app, "info-reference-card")
    }

    @MainActor
    func testAX3SheetWrapsAndPushes() {
        let app = launch(["-screen", "sources", "-dynamic-type", "ax3"])
        let window = app.windowFrame
        // The nav-bar large title truncated at AX3; the title is a wrapping in-content header there.
        let title = waitFor(app, "info-sheet-title")
        XCTAssertEqual(title.label, "About & Guides")
        assertInsideWindow(title, name: "sheet title", window: window)
        let wavesCard = waitFor(app, "info-waves-card")
        assertInsideWindow(wavesCard, name: "Waves card", window: window)
        let heatCard = waitFor(app, "info-heat-card")
        XCTAssertLessThanOrEqual(heatCard.frame.maxX, window.maxX + 0.5, "Heat card clips right at AX3")
        wavesCard.tap()
        waitFor(app, "explainer-waves")
        let reef = waitFor(app, "explainer-waves-2-diagram")
        XCTAssertLessThanOrEqual(reef.frame.maxX, window.maxX + 0.5, "diagram clips right at AX3")
    }
}
