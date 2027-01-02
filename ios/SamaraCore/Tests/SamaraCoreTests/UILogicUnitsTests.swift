import XCTest
@testable import SamaraCore

final class UILogicUnitsTests: XCTestCase {
    func testEveryReadoutCarriesItsUnit() {
        XCTAssertEqual(UILogicUnits.kj(7.44), "7.4 kJ")
        XCTAssertEqual(UILogicUnits.kjWhole(14.6), "15 kJ")
        XCTAssertEqual(UILogicUnits.kjRange(min: 7.1, max: 14.2), "7–14 kJ")
        XCTAssertEqual(UILogicUnits.feet(39.6), "40 ft")
        XCTAssertEqual(UILogicUnits.tideFeet(1.62), "1.6 ft")
        XCTAssertEqual(UILogicUnits.feetRange(low: 22.2, high: 43.8), "22–44 ft")
        XCTAssertEqual(UILogicUnits.spokenFeetRange(low: 22.2, high: 43.8), "22 to 44 feet")
        XCTAssertEqual(UILogicUnits.percent(37.6), "38%")
        XCTAssertEqual(UILogicUnits.uv(2.6), "UV 3")
        XCTAssertEqual(UILogicUnits.degreesC(28.61), "28.6°C")
        XCTAssertEqual(UILogicUnits.degreesCTick(32), "32°C")
        XCTAssertEqual(UILogicUnits.kjAndFeet(kj: 7.4, feet: 40), "7.4 kJ · 40 ft")
        XCTAssertEqual(UILogicUnits.sunShade(sun: 28.6, shade: 25.7), "28.6°C / 25.7°C")
        XCTAssertEqual(UILogicUnits.cloudRainUV(cloud: 38, rain: 8, uv: 3), "38% · 8% · UV 3")
    }

    func testWindStrings() {
        XCTAssertEqual(UILogicUnits.wind(fromDeg: 45, kmh: 14.2, gustKmh: 24.4), "from NE · 14 km/h · gust 24 km/h")
        XCTAssertEqual(UILogicUnits.wind(fromDeg: 33, kmh: 14.2, gustKmh: nil), "from NE · 14 km/h")
        XCTAssertEqual(UILogicUnits.windRange(fromDeg: 50, minKmh: 12, maxKmh: 22), "from NE · 12–22 km/h")
        XCTAssertEqual(UILogicUnits.compass(359), "N")
        XCTAssertEqual(UILogicUnits.compass(-45), "NW")
        XCTAssertEqual(UILogicUnits.compassSpoken(225), "southwest")
        XCTAssertEqual(UILogicUnits.windArrowRotation(fromDeg: 45), 225, accuracy: 0.001)
        XCTAssertEqual(UILogicUnits.windArrowRotation(fromDeg: 270), 90, accuracy: 0.001)
        XCTAssertEqual(
            UILogicUnits.spokenWind(fromDeg: 45, kmh: 14, gustKmh: 24),
            "Wind from northeast, 14 kilometers per hour, gusts to 24 kilometers per hour"
        )
    }

    func testClockStrings() {
        XCTAssertEqual(UILogicUnits.chipClock(hour: 16), "4:00p")
        XCTAssertEqual(UILogicUnits.chipClock(hour: 0), "12:00a")
        XCTAssertEqual(UILogicUnits.chipClock(hour: 12), "12:00p")
        XCTAssertFalse(UILogicUnits.chipClock(hour: 16).contains("Scrub"))
        XCTAssertEqual(UILogicUnits.clock(fractionalHour: 15.45), "3:27p")
        XCTAssertEqual(UILogicUnits.axisClock(hour: 24), "12a")
        XCTAssertEqual(UILogicUnits.axisClock(hour: 15), "3p")
        XCTAssertEqual(UILogicUnits.clockRange(startHour: 6.25, endHour: 8.5), "6:15–8:30a")
        XCTAssertEqual(UILogicUnits.clockRange(startHour: 11.5, endHour: 13), "11:30a–1:00p")
    }

    func testSpokenUnits() {
        XCTAssertEqual(UILogicUnits.spokenKjAndFeet(kj: 7.4, feet: 40), "7.4 kilojoules, 40 feet")
        XCTAssertEqual(UILogicUnits.spokenKj(8.0), "8 kilojoules")
        XCTAssertEqual(UILogicUnits.spokenFeet(1), "1 foot")
        XCTAssertEqual(UILogicUnits.spokenTideFeet(1.6), "1.6 feet")
        XCTAssertEqual(UILogicUnits.spokenPercent(38), "38 percent")
        XCTAssertEqual(UILogicUnits.spokenUV(3), "UV index 3")
        XCTAssertEqual(UILogicUnits.spokenDegreesC(28.6), "28.6 degrees Celsius")
        XCTAssertEqual(UILogicUnits.spokenHour(16), "4 PM")
        XCTAssertEqual(UILogicUnits.spokenHour(12), "noon")
        XCTAssertEqual(UILogicUnits.spokenHour(0), "midnight")
        XCTAssertEqual(UILogicUnits.spokenClock(fractionalHour: 15.45), "3:27 PM")
    }
}
