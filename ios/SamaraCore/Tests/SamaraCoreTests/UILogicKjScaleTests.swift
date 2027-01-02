import XCTest
@testable import SamaraCore

final class UILogicKjScaleTests: XCTestCase {
    func testTicksComeFromTokensAndTopTickCarriesUnit() {
        XCTAssertEqual(UILogicKjScale.dayTicks.first, 0)
        XCTAssertEqual(UILogicKjScale.dayTicks.last, UILogicKjScale.scaleMax)
        let labels = UILogicKjScale.dayTickLabels
        XCTAssertEqual(labels.first, "0")
        XCTAssertEqual(labels.last, "\(Int(UILogicKjScale.scaleMax)) kJ")
        XCTAssertEqual(labels.filter { $0.contains("kJ") }.count, 1)
        XCTAssertTrue(UILogicKjScale.weekTopTickLabel.hasSuffix(" kJ"))
        XCTAssertTrue(UILogicKjScale.historyTopTickLabel.hasSuffix(" kJ"))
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
