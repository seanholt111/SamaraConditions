import XCTest

/// Build 5 UI-test support: deterministic launch, identifier lookups, waits, screenshots,
/// the 44 pt hit-target check and the banned-strings check.
///
/// Every launch passes `-use-fixture -now 2027-01-02T10:15:00-06:00`, so the week is
/// Sat Jan 2 … Fri Jan 8 2027 and the sync pill reads "↻ 10:15a".
enum Fx {
    static let now = "2027-01-02T10:15:00-06:00"
    static let today = "2027-01-02"
    static let week = [
        "2027-01-02", "2027-01-03", "2027-01-04", "2027-01-05",
        "2027-01-06", "2027-01-07", "2027-01-08",
    ]
    static let syncToday = "↻ 10:15a"
    static let title = "Sámara · Carrillo"
    static let pins = [1, 2, 3, 4, 5, 6]
    /// Top to bottom on the Day screen.
    static let plots = ["plot-clouds", "plot-wbgt", "plot-energy", "plot-break"]
    static let weekTabs = ["waves", "heat", "rain-uv"]
    static let timeout: TimeInterval = 10
}

extension XCUIApplication {
    /// First element of any type with this accessibility identifier.
    func node(_ id: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Every element of any type with this accessibility identifier.
    func nodes(_ id: String) -> XCUIElementQuery {
        descendants(matching: .any).matching(identifier: id)
    }

    var windowFrame: CGRect { windows.firstMatch.frame }

    /// iPhone SE class (375 pt wide) vs iPhone 17 class (402 pt wide).
    var isCompactDevice: Bool { windowFrame.width < 390 }

    /// Launched with `-dynamic-type ax3`.
    var isAX3: Bool {
        let args = launchArguments
        guard let index = args.firstIndex(of: "-dynamic-type"), args.indices.contains(index + 1) else {
            return false
        }
        return args[index + 1] == "ax3"
    }

    /// "iphone17", "se", "iphone17-ax3", "se-ax3" (screenshot-name suffix).
    var deviceClass: String {
        (isCompactDevice ? "se" : "iphone17") + (isAX3 ? "-ax3" : "")
    }
}

extension XCUIElement {
    /// `accessibilityValue` as text ("" when absent).
    var stringValue: String { (value as? String) ?? "" }

    /// Label and value together, for "label or value contains" checks.
    var labelAndValue: String { label + " | " + stringValue }
}

/// Regular-expression match on a whole string.
func matches(_ text: String, _ pattern: String) -> Bool {
    text.range(of: pattern, options: .regularExpression) != nil
}

class SamaraUITestCase: XCTestCase {
    // MARK: Launch

    @MainActor
    @discardableResult
    func launch(_ extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-use-fixture", "-now", Fx.now] + extra
        app.launch()
        return app
    }

    /// Launch, then wait for the Day header.
    @MainActor
    @discardableResult
    func launchDay(_ extra: [String] = [], file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let app = launch(extra)
        waitForDay(app, file: file, line: line)
        return app
    }

    /// Launch on Week, then wait for the first row.
    @MainActor
    @discardableResult
    func launchWeek(_ extra: [String] = [], file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let app = launch(["-screen", "week"] + extra)
        waitFor(app, "week-row-0", file: file, line: line)
        return app
    }

    // MARK: Waits

    @MainActor
    func waitForDay(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        waitFor(app, "title", file: file, line: line)
        waitFor(app, "sync-pill", file: file, line: line)
    }

    @MainActor
    @discardableResult
    func waitFor(
        _ app: XCUIApplication,
        _ id: String,
        timeout: TimeInterval = Fx.timeout,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        let element = app.node(id)
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "missing element '\(id)'", file: file, line: line)
        return element
    }

    @MainActor
    func waitUntil(_ predicate: NSPredicate, _ element: XCUIElement, timeout: TimeInterval = Fx.timeout) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    @MainActor
    func waitGone(_ element: XCUIElement, timeout: TimeInterval = Fx.timeout) -> Bool {
        waitUntil(NSPredicate(format: "exists == false"), element, timeout: timeout)
    }

    @MainActor
    func waitSelected(_ element: XCUIElement, timeout: TimeInterval = Fx.timeout) -> Bool {
        waitUntil(NSPredicate(format: "isSelected == true"), element, timeout: timeout)
    }

    @MainActor
    func waitLabel(_ element: XCUIElement, equals text: String, timeout: TimeInterval = Fx.timeout) -> Bool {
        waitUntil(NSPredicate(format: "label == %@", text), element, timeout: timeout)
    }

    @MainActor
    func waitLabel(_ element: XCUIElement, beginsWith text: String, timeout: TimeInterval = Fx.timeout) -> Bool {
        waitUntil(NSPredicate(format: "label BEGINSWITH %@", text), element, timeout: timeout)
    }

    @MainActor
    func assertSyncPill(
        _ app: XCUIApplication,
        equals text: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let pill = waitFor(app, "sync-pill", file: file, line: line)
        XCTAssertTrue(waitLabel(pill, equals: text), "sync pill reads '\(pill.label)', expected '\(text)'", file: file, line: line)
    }

    /// Visible text of a time chip ("4:00p"). The chip text is the label; older builds put the
    /// spoken hour in the label and the chip text in the value, so accept either.
    @MainActor
    func chipText(_ chip: XCUIElement) -> String {
        let clock = "^[0-9]{1,2}:[0-9]{2}"
        if matches(chip.label, clock) { return chip.label }
        return chip.stringValue
    }

    /// Waits until the chip's text (label or value) equals `text`.
    @MainActor
    func waitChip(_ chip: XCUIElement, equals text: String, timeout: TimeInterval = Fx.timeout) -> Bool {
        waitUntil(NSPredicate(format: "label == %@ OR value == %@", text, text), chip, timeout: timeout)
    }

    /// Waits until the chip's text (label or value) begins with `text`.
    @MainActor
    func waitChip(_ chip: XCUIElement, beginsWith text: String, timeout: TimeInterval = Fx.timeout) -> Bool {
        waitUntil(NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", text, text), chip, timeout: timeout)
    }

    @MainActor
    func assertTimeChip(
        _ app: XCUIApplication,
        equals text: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let chip = waitFor(app, "time-chip", file: file, line: line)
        XCTAssertTrue(waitChip(chip, equals: text), "time chip reads '\(chipText(chip))', expected '\(text)'", file: file, line: line)
    }

    /// Small pause so animations settle (screenshots, post-drag persistence checks).
    func settle(_ seconds: TimeInterval = 0.8) {
        Thread.sleep(forTimeInterval: seconds)
    }

    // MARK: Scrolling

    /// Swipe up (then down) on `surface` until `element` exists and is hittable.
    @MainActor
    @discardableResult
    func reveal(_ element: XCUIElement, swiping surface: XCUIElement, maxSwipes: Int = 5) -> Bool {
        if element.exists && element.isHittable { return true }
        for _ in 0..<maxSwipes {
            surface.swipeUp()
            if element.exists && element.isHittable { return true }
        }
        for _ in 0..<(maxSwipes * 2) {
            surface.swipeDown()
            if element.exists && element.isHittable { return true }
        }
        return element.exists && element.isHittable
    }

    // MARK: Screenshots

    /// Full-screen attachment named "<NN>-<criterion>-<device class>", e.g. "02-day-scrub-4p-se-ax3".
    /// Kept always so the Mac's extract step can copy it to the screenshots folder.
    @MainActor
    func shot(_ app: XCUIApplication, _ name: String) {
        settle()
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(app.deviceClass)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: Hit targets

    /// 44 pt hit-target check. Passes when the accessibility frame is at least 44 pt tall.
    /// The screens pad hit areas invisibly (contentShape), so when the frame reports only the
    /// visible pill, fall back to tapping `fallbackOffset` pt from the centre and require the
    /// element to become selected. The element must not already be selected.
    @MainActor
    func assertHitTarget(
        _ element: XCUIElement,
        name: String,
        fallbackOffset: CGFloat,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(element.exists, "missing \(name)", file: file, line: line)
        let height = element.frame.height
        if height >= 44 { return }
        XCTAssertFalse(
            element.isSelected,
            "\(name) is \(height) pt tall and already selected; cannot verify its padded hit area",
            file: file,
            line: line
        )
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 0, dy: fallbackOffset))
            .tap()
        XCTAssertTrue(
            waitSelected(element, timeout: 3),
            "\(name): frame is \(height) pt and a tap \(fallbackOffset) pt from its centre did not select it (44 pt hit target)",
            file: file,
            line: line
        )
    }

    // MARK: Banned strings (spec section 1 and 13)

    /// No static text or button whose label contains "Low tide only", "Scrub", "calm",
    /// "normal" or "big" as a whole, case-sensitive word ("Biggest" and "normally" are allowed).
    @MainActor
    func assertNoBannedStrings(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let banned = ["Low tide only", "Scrub", "calm", "normal", "big"]
        for word in banned {
            let pattern = "(?s).*\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b.*"
            let predicate = NSPredicate(format: "label MATCHES %@", pattern)
            let queries: [(String, XCUIElementQuery)] = [("static text", app.staticTexts), ("button", app.buttons)]
            for (kind, query) in queries {
                let hits = query.matching(predicate)
                if hits.count > 0 {
                    XCTFail("banned string '\(word)' in \(kind) '\(hits.firstMatch.label)'", file: file, line: line)
                }
            }
        }
    }

    // MARK: Frames

    @MainActor
    func assertInsideWindow(
        _ element: XCUIElement,
        name: String,
        window: CGRect,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let frame = element.frame
        XCTAssertGreaterThanOrEqual(frame.minX, window.minX - 0.5, "\(name) clips left: \(frame)", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxX, window.maxX + 0.5, "\(name) clips right: \(frame)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minY, window.minY - 0.5, "\(name) clips top: \(frame)", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxY, window.maxY + 0.5, "\(name) clips bottom: \(frame)", file: file, line: line)
    }
}
