import XCTest
@testable import SamaraCore

final class UILogicDayLayoutTests: XCTestCase {
    typealias L = UILogicDayLayout

    // MARK: Scrub vs scroll

    func testVerticalAndDiagonalDragsYieldToScroll() {
        XCTAssertFalse(L.dragScrubs(dx: 0, dy: 0))
        XCTAssertFalse(L.dragScrubs(dx: 0, dy: -200))
        XCTAssertFalse(L.dragScrubs(dx: 10, dy: -12))
        XCTAssertFalse(L.dragScrubs(dx: 12, dy: 10), "exactly 1.2× is not enough")
        XCTAssertFalse(L.dragScrubs(dx: 0, dy: 12))
    }

    func testMostlyHorizontalDragsScrub() {
        XCTAssertTrue(L.dragScrubs(dx: 12.1, dy: 10))
        XCTAssertTrue(L.dragScrubs(dx: -30, dy: 4))
        XCTAssertTrue(L.dragScrubs(dx: 10, dy: 0))
    }

    // MARK: AX3 day strip

    private func peekWidth(available: Double, chip: Double, leading: Double = 52, spacing: Double = 6) -> Double {
        // Space left for the partially visible chip after whole chips.
        var x = leading + spacing
        while x + chip <= available { x += chip + spacing }
        return available - x
    }

    func testStripShowsAPartialNextChipOnIPhone17AndSE() {
        for available in [390.0, 363.0] {
            let chip = L.stripChipWidth(available: available, leading: 52, spacing: 6, minChip: 80)
            XCTAssertGreaterThanOrEqual(chip, 80)
            let peek = peekWidth(available: available, chip: chip)
            XCTAssertGreaterThan(peek, chip * 0.3, "available \(available): peek \(peek) of chip \(chip)")
            XCTAssertLessThan(peek, chip * 0.5, "available \(available): peek \(peek) of chip \(chip)")
        }
    }

    func testStripChipNeverBelowMinimum() {
        XCTAssertEqual(L.stripChipWidth(available: 120, leading: 52, spacing: 6, minChip: 80), 80)
        XCTAssertEqual(L.stripChipWidth(available: 0, leading: 52, spacing: 6, minChip: 80), 80)
    }

    func testStripFillsEvenlyWhenEverythingFits() {
        let chip = L.stripChipWidth(available: 1000, leading: 52, spacing: 6, minChip: 80)
        XCTAssertEqual(52 + 7 * (chip + 6), 1000, accuracy: 1e-9)
    }
}
