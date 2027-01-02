import XCTest
@testable import SamaraCore

final class UILogicMapTests: XCTestCase {
    typealias M = UILogicMap

    /// The six real pins (wave-review/pins.json).
    static let pins: [(id: Int, lat: Double, lon: Double)] = [
        (1, 9.876198, -85.531248),
        (2, 9.879045, -85.527758),
        (3, 9.871714, -85.510179),
        (4, 9.867149, -85.499279),
        (5, 9.87095, -85.490952),
        (6, 9.867202, -85.483922),
    ]

    /// Map sizes used on screen: Day 17, Day SE, Week 17, Week SE.
    static let sizes: [(w: Double, h: Double)] = [(386, 108), (363, 78), (386, 96), (363, 72)]

    func projected(width: Double, height: Double) -> [M.PinPoint] {
        Self.pins.map { pin in
            M.PinPoint(id: pin.id, point: M.project(lat: pin.lat, lon: pin.lon, width: width, height: height))
        }
    }

    // MARK: Projection

    func testProjectionCornersAndFormula() {
        let topLeft = M.project(lat: 9.8865, lon: -85.5405, width: 386, height: 108)
        XCTAssertEqual(topLeft.x, 0, accuracy: 1e-9)
        XCTAssertEqual(topLeft.y, 0, accuracy: 1e-9)
        let bottomRight = M.project(lat: 9.8555, lon: -85.4775, width: 386, height: 108)
        XCTAssertEqual(bottomRight.x, 386, accuracy: 1e-6)
        XCTAssertEqual(bottomRight.y, 108, accuracy: 1e-6)
        // x = (lon + 85.5405) / 0.0630 · width, y = (9.8865 − lat) / 0.0310 · height
        let p6 = M.project(lat: 9.867202, lon: -85.483922, width: 386, height: 108)
        XCTAssertEqual(p6.x, (-85.483922 + 85.5405) / 0.0630 * 386, accuracy: 1e-6)
        XCTAssertEqual(p6.y, (9.8865 - 9.867202) / 0.0310 * 108, accuracy: 1e-6)
    }

    func testUnprojectRoundTrips() {
        for size in Self.sizes {
            for pin in Self.pins {
                let point = M.project(lat: pin.lat, lon: pin.lon, width: size.w, height: size.h)
                let back = M.unproject(x: point.x, y: point.y, width: size.w, height: size.h)
                XCTAssertEqual(back.lat, pin.lat, accuracy: 1e-9)
                XCTAssertEqual(back.lon, pin.lon, accuracy: 1e-9)
            }
        }
    }

    func testAllSixPinsLandInsideTheImage() {
        for size in Self.sizes {
            for pin in projected(width: size.w, height: size.h) {
                XCTAssertTrue(M.isInside(pin.point, width: size.w, height: size.h), "pin \(pin.id) at \(size)")
                // Not on the very edge either: the dot (r ≈ 6 pt) is fully visible.
                XCTAssertGreaterThan(pin.point.x, 6)
                XCTAssertLessThan(pin.point.x, size.w - 6)
                XCTAssertGreaterThan(pin.point.y, 6)
                XCTAssertLessThan(pin.point.y, size.h - 6)
            }
        }
    }

    // MARK: Hit resolver

    func testP1AndP2AreApartOnSEAndTheResolverPicksTheNearer() {
        let pins = projected(width: 363, height: 78)
        let p1 = pins[0].point
        let p2 = pins[1].point
        let gap = hypot(p1.x - p2.x, p1.y - p2.y)
        XCTAssertGreaterThan(gap, 12, "P1 and P2 must not overlap at 363 pt")
        // A tap 30% of the way from P1 to P2 is nearer P1; 70% is nearer P2.
        let nearP1 = M.MapPoint(x: p1.x + (p2.x - p1.x) * 0.3, y: p1.y + (p2.y - p1.y) * 0.3)
        let nearP2 = M.MapPoint(x: p1.x + (p2.x - p1.x) * 0.7, y: p1.y + (p2.y - p1.y) * 0.7)
        XCTAssertEqual(M.nearestPin(tap: nearP1, pins: pins), 1)
        XCTAssertEqual(M.nearestPin(tap: nearP2, pins: pins), 2)
        XCTAssertEqual(M.nearestPin(tap: p1, pins: pins), 1)
        XCTAssertEqual(M.nearestPin(tap: p2, pins: pins), 2)
    }

    func testEveryPinSelectsItselfWhenTapped() {
        for size in Self.sizes {
            let pins = projected(width: size.w, height: size.h)
            for pin in pins {
                XCTAssertEqual(M.nearestPin(tap: pin.point, pins: pins), pin.id)
            }
        }
    }

    func testTapFiftyPointsFromEveryPinSelectsNothing() {
        let pins = [
            M.PinPoint(id: 1, point: M.MapPoint(x: 100, y: 100)),
            M.PinPoint(id: 2, point: M.MapPoint(x: 300, y: 100)),
        ]
        XCTAssertNil(M.nearestPin(tap: M.MapPoint(x: 150, y: 100), pins: pins))
        XCTAssertNil(M.nearestPin(tap: M.MapPoint(x: 100, y: 150), pins: pins))
        XCTAssertEqual(M.nearestPin(tap: M.MapPoint(x: 143, y: 100), pins: pins), 1)
        XCTAssertNil(M.nearestPin(tap: M.MapPoint(x: 0, y: 0), pins: []))
    }

    func testFarCornerOfTheRealMapSelectsNothing() {
        // Top-left corner of the Day map is > 44 pt from every pin.
        let pins = projected(width: 386, height: 108)
        let corner = M.MapPoint(x: 0, y: 0)
        XCTAssertTrue(pins.allSatisfy { hypot($0.point.x, $0.point.y) > 50 })
        XCTAssertNil(M.nearestPin(tap: corner, pins: pins))
    }

    // MARK: Chips

    func testChipOffsetTable() {
        XCTAssertEqual(M.chipOffset(pin: 1, week: false, compact: false), M.MapPoint(x: -32, y: 10))
        XCTAssertEqual(M.chipOffset(pin: 2, week: false, compact: true), M.MapPoint(x: 23, y: -12))
        XCTAssertEqual(M.chipOffset(pin: 3, week: false, compact: false), M.MapPoint(x: 22, y: -12))
        XCTAssertEqual(M.chipOffset(pin: 4, week: false, compact: false), M.MapPoint(x: -24, y: 11))
        XCTAssertEqual(M.chipOffset(pin: 5, week: false, compact: false), M.MapPoint(x: -8, y: -16))
        XCTAssertEqual(M.chipOffset(pin: 5, week: false, compact: true), M.MapPoint(x: -28, y: -10))
        XCTAssertEqual(M.chipOffset(pin: 6, week: false, compact: false), M.MapPoint(x: 0, y: 16))
        XCTAssertEqual(M.chipOffset(pin: 1, week: true, compact: false), M.MapPoint(x: -28, y: 10))
        XCTAssertEqual(M.chipOffset(pin: 2, week: true, compact: true), M.MapPoint(x: 23, y: -11))
        XCTAssertEqual(M.chipOffset(pin: 3, week: true, compact: false), M.MapPoint(x: 21, y: -11))
        XCTAssertEqual(M.chipOffset(pin: 4, week: true, compact: false), M.MapPoint(x: -23, y: 10))
        XCTAssertEqual(M.chipOffset(pin: 5, week: true, compact: true), M.MapPoint(x: -8, y: -17))
        XCTAssertEqual(M.chipOffset(pin: 6, week: true, compact: false), M.MapPoint(x: 2, y: 16))
    }

    func testChipText() {
        XCTAssertEqual(M.chipText(kj: 7.8), "7.8 kJ")
        XCTAssertEqual(M.chipText(kj: 3.94), "3.9 kJ")
        XCTAssertEqual(M.chipText(kj: nil), "— kJ")
    }

    func testChipCenterStaysInsideTheMap() {
        let center = M.chipCenter(pin: M.MapPoint(x: 5, y: 3), offset: M.MapPoint(x: -32, y: -12),
                                  chipWidth: 36, chipHeight: 12, width: 363, height: 78)
        XCTAssertEqual(center.x, 20, accuracy: 1e-9)
        XCTAssertEqual(center.y, 7, accuracy: 1e-9)
    }

    func testChipIsPushedOffTheWindPill() {
        let pill = M.MapRect(x: 200, y: 5, width: 157, height: 18)
        let center = M.chipCenter(pin: M.MapPoint(x: 285, y: 30), offset: M.MapPoint(x: -8, y: -16),
                                  chipWidth: 36, chipHeight: 12, width: 363, height: 78, avoid: [pill])
        let chip = M.MapRect(x: center.x - 18, y: center.y - 6, width: 36, height: 12)
        XCTAssertFalse(chip.intersects(pill))
        XCTAssertGreaterThanOrEqual(chip.y, pill.maxY)
    }

    func testSEChipsAndLeaderLinesClearTheWindPill() {
        // Spec 13: on SE the P1/P2 leader lines and the P5 chip clear the wind pill.
        let width = 363.0
        let height = 78.0
        let font = 8.6
        let text = "from NE · 14 km/h · gust 24 km/h"
        let pillWidth = M.estimatedTextWidth(text, fontSize: 7.2) + 26
        let pill = M.MapRect(x: width - pillWidth - 6, y: 5, width: pillWidth, height: 18)
        let pins = projected(width: width, height: height)
        for pin in pins {
            let size = M.estimatedChipSize(text: "7.8 kJ", fontSize: font)
            let center = M.chipCenter(pin: pin.point, offset: M.chipOffset(pin: pin.id, week: false, compact: true),
                                      chipWidth: size.width, chipHeight: size.height,
                                      width: width, height: height, avoid: [pill])
            let chip = M.MapRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                                 width: size.width, height: size.height)
            XCTAssertFalse(chip.intersects(pill), "chip \(pin.id)")
            if pin.id <= 2 {
                XCTAssertLessThan(max(pin.point.x, center.x), pill.x, "leader line \(pin.id)")
            }
        }
    }

    // MARK: Glow

    func testGlowTraceKeepsTheSeawardPointPerBucket() {
        let coast = [[M.MapPoint(x: 10, y: 20), M.MapPoint(x: 10.5, y: 30), M.MapPoint(x: 20, y: 25)],
                     [M.MapPoint(x: 10.2, y: 5)]]
        let trace = M.glowTrace(coast: coast)
        XCTAssertEqual(trace, [M.MapPoint(x: 10.5, y: 30), M.MapPoint(x: 20, y: 25)])
    }

    func testGlowSegmentsWithin16ptAnd9ptVertical() {
        let pin = M.MapPoint(x: 100, y: 50)
        let trace = [
            M.MapPoint(x: 80, y: 50),   // 20 pt away: out
            M.MapPoint(x: 86, y: 50),   // 14: in
            M.MapPoint(x: 95, y: 48),   // in
            M.MapPoint(x: 100, y: 60),  // dy 10: out (vertical)
            M.MapPoint(x: 105, y: 52),  // in
            M.MapPoint(x: 110, y: 55),  // in (hypot 11.2)
            M.MapPoint(x: 117, y: 50),  // 17: out
        ]
        let runs = M.glowSegments(trace: trace, pin: pin)
        XCTAssertEqual(runs.count, 2)
        XCTAssertEqual(runs[0], [M.MapPoint(x: 86, y: 50), M.MapPoint(x: 95, y: 48)])
        XCTAssertEqual(runs[1], [M.MapPoint(x: 105, y: 52), M.MapPoint(x: 110, y: 55)])
        // A lone point is not a stretch.
        XCTAssertTrue(M.glowSegments(trace: [M.MapPoint(x: 100, y: 50)], pin: pin).isEmpty)
    }

    // MARK: Dump glyphs

    func testDayDumpGlyphState() {
        XCTAssertEqual(M.dayDumpGlyph(dumpHours: [15, 16], hour: 16), .solid)
        XCTAssertEqual(M.dayDumpGlyph(dumpHours: [15, 16], hour: 10), .ring)
        XCTAssertEqual(M.dayDumpGlyph(dumpHours: [16], hour: 16), .solid)
        XCTAssertEqual(M.dayDumpGlyph(dumpHours: [], hour: 16), .none)
    }

    func testWeekDumpGlyphState() {
        XCTAssertEqual(M.weekDumpGlyph(weekDumpHours: 4), .solid)
        XCTAssertEqual(M.weekDumpGlyph(weekDumpHours: 0), .none)
    }

    // MARK: Spoken labels

    func testPinSpokenLabels() {
        XCTAssertEqual(
            M.pinSpokenLabel(id: 6, name: "Carrillo east end", kj: 7.8, context: .day(hour: 16, dumpHours: [15, 16])),
            "Pin 6, Carrillo east end, 7.8 kilojoules, shore dump at 4 PM"
        )
        XCTAssertEqual(
            M.pinSpokenLabel(id: 3, name: "Sámara southeast", kj: 3.9, context: .day(hour: 10, dumpHours: [])),
            "Pin 3, Sámara southeast, 3.9 kilojoules"
        )
        XCTAssertEqual(
            M.pinSpokenLabel(id: 5, name: "Carrillo middle", kj: 4.0, context: .day(hour: 10, dumpHours: [15, 16, 17])),
            "Pin 5, Carrillo middle, 4 kilojoules, shore dump today between 3 PM and 5 PM"
        )
        XCTAssertEqual(
            M.pinSpokenLabel(id: 5, name: "Carrillo middle", kj: nil, context: .day(hour: 10, dumpHours: [16])),
            "Pin 5, Carrillo middle, wave energy not available, shore dump today at 4 PM"
        )
        XCTAssertEqual(
            M.pinSpokenLabel(id: 6, name: "Carrillo east end", kj: 14.2, context: .week(dumpHours: 6)),
            "Pin 6, Carrillo east end, 7-day day peak 14.2 kilojoules, shore dump this week"
        )
        XCTAssertEqual(
            M.pinSpokenLabel(id: 1, name: "Sámara northwest", kj: 3.9, context: .week(dumpHours: 0)),
            "Pin 1, Sámara northwest, 7-day day peak 3.9 kilojoules"
        )
        XCTAssertEqual(M.pinSpokenLabel(id: 2, name: "Sámara town", kj: 5, context: .plain), "Pin 2, Sámara town")
    }

    // MARK: Legend and wind

    func testLegendStringsComeFromTheTokens() {
        XCTAssertEqual(M.legendText(week: false), UILogicKjScale.dayLegend)
        XCTAssertEqual(M.legendText(week: true), UILogicKjScale.weekLegend)
        XCTAssertTrue(M.legendLow(week: true).hasPrefix("7d day peak "))
        XCTAssertTrue(M.legendHigh().hasSuffix("+ kJ"))
        XCTAssertEqual(
            M.legendSpoken(week: false),
            "\(UILogicKjScale.spokenLegend). Red triangle, shore dump. Dashed line, estimated reef."
        )
        XCTAssertFalse(M.legendText(week: false).contains("16"))
    }

    func testLegendMaxWidthStopsAtObstaclesInItsBand() {
        let inBand = M.MapRect(x: 200, y: 60, width: 36, height: 13)
        let above = M.MapRect(x: 100, y: 10, width: 36, height: 13)
        XCTAssertEqual(M.legendMaxWidth(obstacles: [inBand, above], legendX: 6, legendTop: 62, legendBottom: 76,
                                        mapWidth: 363), 190, accuracy: 1e-9)
        XCTAssertEqual(M.legendMaxWidth(obstacles: [above], legendX: 6, legendTop: 62, legendBottom: 76,
                                        mapWidth: 363), 351, accuracy: 1e-9)
    }

    func testWindPill() {
        let day = M.dayWind(fromDeg: 45, kmh: 14.2, gustKmh: 24.4)
        XCTAssertEqual(day?.text, "from NE · 14 km/h · gust 24 km/h")
        XCTAssertEqual(day?.spoken, "Wind from northeast, 14 kilometers per hour, gusts to 24 kilometers per hour")
        XCTAssertEqual(day?.arrowRotation ?? -1, 225, accuracy: 1e-9)
        XCTAssertNil(M.dayWind(fromDeg: nil, kmh: 14, gustKmh: 20))
        XCTAssertNil(M.dayWind(fromDeg: 45, kmh: nil, gustKmh: 20))
        let week = M.weekWind(fromDeg: 50, minKmh: 12, maxKmh: 22)
        XCTAssertEqual(week.text, "from NE · 12–22 km/h")
        XCTAssertEqual(week.spoken, "Wind from northeast, 12 to 22 kilometers per hour")
    }

    func testNoBannedWordsInMapStrings() {
        let banned = ["calm", "normal", "big", "scrub", "low tide only", "good", "bad", "poor", "fair", "epic"]
        let strings = [
            M.legendText(week: false), M.legendText(week: true), M.legendSpoken(week: false), M.legendSpoken(week: true),
            M.pinSpokenLabel(id: 6, name: "x", kj: 7.8, context: .day(hour: 16, dumpHours: [16])),
            M.pinSpokenLabel(id: 6, name: "x", kj: 7.8, context: .day(hour: 10, dumpHours: [16, 17])),
            M.pinSpokenLabel(id: 6, name: "x", kj: nil, context: .week(dumpHours: 2)),
        ]
        for text in strings {
            let lower = text.lowercased()
            for word in banned {
                XCTAssertFalse(lower.contains(word), "\(word) in \(text)")
            }
        }
    }
}
