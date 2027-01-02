import XCTest
@testable import SamaraCore

final class UILogicKjScaleTests: XCTestCase {
    func testTicksComeFromTokensAndTopTickCarriesUnit() {
        XCTAssertEqual(UILogicKjScale.dayTicks.first, 0)
        XCTAssertEqual(UILogicKjScale.dayTicks.last, UILogicKjScale.scaleMax)
        let labels = UILogicKjScale.dayTickLabels
        XCTAssertEqual(labels.first, "0")
        XCTAssertEqual(labels.last, "\(UILogicKjScale.number(UILogicKjScale.scaleMax)) kJ")
        XCTAssertEqual(labels.filter { $0.contains("kJ") }.count, 1)
        XCTAssertTrue(UILogicKjScale.weekTopTickLabel.hasSuffix(" kJ"))
        XCTAssertTrue(UILogicKjScale.historyTopTickLabel.hasSuffix(" kJ"))
    }

    /// Tick step and count follow whatever scaleMax the merge picks; the top tick is always the
    /// token itself and there are never more than 6 ticks (SE energy plot height).
    func testTickStepDerivesFromAnyScaleMax() {
        XCTAssertEqual(UILogicKjScale.tickStep(for: 10), 2)
        XCTAssertEqual(UILogicKjScale.tickStep(for: 8), 2)
        XCTAssertEqual(UILogicKjScale.tickStep(for: 12), 3)
        XCTAssertEqual(UILogicKjScale.tickStep(for: 15), 3)
        XCTAssertEqual(UILogicKjScale.tickStep(for: 6), 2)
        XCTAssertEqual(UILogicKjScale.tickStep(for: 5), 1)
        XCTAssertEqual(UILogicKjScale.tickStep(for: 7.5), 2.5)
        for top in [4.0, 5, 6, 7, 7.5, 8, 9, 10, 11, 12, 14, 15, 16, 20, 25, 30] {
            let step = UILogicKjScale.tickStep(for: top)
            let intervals = (top / step).rounded()
            XCTAssertLessThanOrEqual(intervals, Double(UILogicKjScale.maxTickIntervals), "top \(top)")
            XCTAssertEqual(intervals * step, top, accuracy: 1e-9, "top \(top) must be the top tick")
        }
        XCTAssertEqual(UILogicKjScale.dayTickStep, UILogicKjScale.tickStep(for: UILogicKjScale.scaleMax))
        XCTAssertLessThanOrEqual(UILogicKjScale.dayTicks.count, UILogicKjScale.maxTickIntervals + 1)
    }

    func testTokenNumbersAreNotTruncated() {
        XCTAssertEqual(UILogicKjScale.number(10), "10")
        XCTAssertEqual(UILogicKjScale.number(7.5), "7.5")
        XCTAssertEqual(UILogicKjScale.tickLabel(12), "12 kJ")
    }

    func testCapLabelNeverReadsOnScale() {
        XCTAssertEqual(UILogicKjScale.capLabel(peak: 8.4, top: 8), "▲ 8.4 kJ")
        XCTAssertEqual(UILogicKjScale.capLabel(peak: 8.6, top: 8), "▲ 9 kJ")
        XCTAssertEqual(UILogicKjScale.capLabel(peak: 49, top: 10), "▲ 49 kJ")
    }

    func testFixedScaleClampsAndCaps() {
        let top = UILogicKjScale.scaleMax
        XCTAssertEqual(UILogicKjScale.clamped(top + 21), top)
        XCTAssertEqual(UILogicKjScale.clamped(-1), 0)
        XCTAssertEqual(UILogicKjScale.fraction(top / 2), 0.5, accuracy: 1e-9)
        XCTAssertEqual(UILogicKjScale.fraction(top * 3), 1)
        XCTAssertNil(UILogicKjScale.capLabel(peak: top))
        XCTAssertNil(UILogicKjScale.capLabel(peak: nil))
        XCTAssertEqual(UILogicKjScale.capLabel(peak: 31, top: 10), "▲ 31 kJ")
        let cap = UILogicKjScale.capHour(values: [1, nil, 12, 31, 9], top: 10)
        XCTAssertEqual(cap?.hour, 3)
        XCTAssertEqual(cap?.value, 31)
        XCTAssertNil(UILogicKjScale.capHour(values: [1, 2, 3], top: 10))
    }

    func testGlowIndexFollowsStops() {
        let stops = UILogicKjScale.glowStops
        XCTAssertEqual(stops.count, 3)
        XCTAssertEqual(UILogicKjScale.glowIndex(stops[0] - 0.1), 0)
        XCTAssertEqual(UILogicKjScale.glowIndex(stops[0]), 1)
        XCTAssertEqual(UILogicKjScale.glowIndex(stops[1]), 2)
        XCTAssertEqual(UILogicKjScale.glowIndex(stops[2] + 40), 3)
    }

    func testLegendsStateUnits() {
        XCTAssertTrue(UILogicKjScale.dayLegend.contains("+ kJ"))
        XCTAssertTrue(UILogicKjScale.weekLegend.contains("day peak"))
        XCTAssertTrue(UILogicKjScale.weekLegend.contains("+ kJ"))
        XCTAssertTrue(UILogicKjScale.spokenLegend.hasSuffix("or more kilojoules"))
        XCTAssertTrue(UILogicKjScale.spokenAxis.hasSuffix("kilojoules"))
    }

    func testPeakUsesDaylightHoursOnly() {
        var hourly: [Double?] = Array(repeating: 3.0, count: 24)
        hourly[20] = 31 // night artifact must not count as the day peak
        hourly[2] = 0.5
        hourly[9] = 5.5
        hourly[18] = 2.0
        let range = UILogicKjScale.daylightRange(hourly)
        XCTAssertEqual(range?.max, 5.5)
        XCTAssertEqual(range?.min, 2.0)
        XCTAssertNil(UILogicKjScale.daylightRange(Array(repeating: nil, count: 24)))
    }
}
