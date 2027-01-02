import XCTest
@testable import SamaraCore

final class UILogicDayPlotTests: XCTestCase {
    typealias P = UILogicDayPlot

    // iPhone 17 plot stack: 386 pt wide, 36 / 37 pt gutters → 313 pt plot, 13.04 pt slots.
    let width = 386.0, padL = 36.0, padR = 37.0

    // MARK: Geometry

    func testXForHourMapsLinearly() {
        XCTAssertEqual(P.x(hour: 0, totalWidth: width, padL: padL, padR: padR), 36, accuracy: 1e-9)
        XCTAssertEqual(P.x(hour: 24, totalWidth: width, padL: padL, padR: padR), 349, accuracy: 1e-9)
        XCTAssertEqual(P.x(hour: 12, totalWidth: width, padL: padL, padR: padR), 192.5, accuracy: 1e-9)
    }

    func testSlotCenterIsHalfHourIn() {
        let slot = P.slotWidth(totalWidth: width, padL: padL, padR: padR)
        XCTAssertEqual(slot, 313.0 / 24, accuracy: 1e-9)
        XCTAssertEqual(P.slotCenterX(hour: 16, totalWidth: width, padL: padL, padR: padR),
                       36 + 16.5 * slot, accuracy: 1e-9)
    }

    func testHourForXRoundTripsAndClamps() {
        for hour in 0..<24 {
            let x = P.slotCenterX(hour: hour, totalWidth: width, padL: padL, padR: padR)
            XCTAssertEqual(P.hour(x: x, totalWidth: width, padL: padL, padR: padR), hour)
        }
        XCTAssertEqual(P.hour(x: 0, totalWidth: width, padL: padL, padR: padR), 0)
        XCTAssertEqual(P.hour(x: -50, totalWidth: width, padL: padL, padR: padR), 0)
        XCTAssertEqual(P.hour(x: 349, totalWidth: width, padL: padL, padR: padR), 23)
        XCTAssertEqual(P.hour(x: 400, totalWidth: width, padL: padL, padR: padR), 23)
        XCTAssertEqual(P.hour(x: 100, totalWidth: 10, padL: padL, padR: padR), 0)
    }

    func testYClampsInsideInsets() {
        XCTAssertEqual(P.y(value: 0, lower: 0, upper: 100, height: 110), 103, accuracy: 1e-9)
        XCTAssertEqual(P.y(value: 100, lower: 0, upper: 100, height: 110), 8, accuracy: 1e-9)
        XCTAssertEqual(P.y(value: 250, lower: 0, upper: 100, height: 110), 8, accuracy: 1e-9)
        XCTAssertEqual(P.y(value: -5, lower: 0, upper: 100, height: 110), 103, accuracy: 1e-9)
    }

    func testChipClampsThirtyPointsFromEdges() {
        XCTAssertEqual(P.chipCenterX(scrubX: 10, totalWidth: 386), 30)
        XCTAssertEqual(P.chipCenterX(scrubX: 380, totalWidth: 386), 356)
        XCTAssertEqual(P.chipCenterX(scrubX: 200, totalWidth: 386), 200)
    }

    func testSteppedHourClamps() {
        XCTAssertEqual(P.steppedHour(23, by: 1), 23)
        XCTAssertEqual(P.steppedHour(0, by: -1), 0)
        XCTAssertEqual(P.steppedHour(16, by: 1), 17)
    }

    // MARK: WBGT bands

    func testWBGTBandIndexUsesShippedEffortBands() {
        XCTAssertEqual(P.wbgtBandIndex(sunC: 24.0), 0)
        XCTAssertEqual(P.wbgtBandIndex(sunC: 25.69), 0)
        XCTAssertEqual(P.wbgtBandIndex(sunC: 25.7), 1)
        XCTAssertEqual(P.wbgtBandIndex(sunC: 27.89), 1)
        XCTAssertEqual(P.wbgtBandIndex(sunC: 27.9), 2)
        XCTAssertEqual(P.wbgtBandIndex(sunC: 30.09), 2)
        XCTAssertEqual(P.wbgtBandIndex(sunC: 30.1), 3)
        XCTAssertEqual(P.wbgtBandIndex(sunC: 33.0), 3)
    }

    // MARK: Axes

    func testAxisTopExtension() {
        XCTAssertEqual(P.axisTop(dataMax: nil, baseTop: 150, step: 50), 150)
        XCTAssertEqual(P.axisTop(dataMax: 120, baseTop: 150, step: 50), 150)
        XCTAssertEqual(P.axisTop(dataMax: 150, baseTop: 150, step: 50), 150)
        XCTAssertEqual(P.axisTop(dataMax: 151, baseTop: 150, step: 50), 200)
        XCTAssertEqual(P.axisTop(dataMax: 8.4, baseTop: 8, step: 4), 12)
        XCTAssertEqual(P.axisTop(dataMax: .nan, baseTop: 8, step: 4), 8)
        XCTAssertEqual(P.axisBottom(dataMin: -0.6, baseBottom: 0, step: 1), -1)
        XCTAssertEqual(P.axisBottom(dataMin: 0.3, baseBottom: 0, step: 1), 0)
    }

    func testTickLabelsPutUnitOnTopTickOnly() {
        XCTAssertEqual(P.cloudAxis().labels, ["0", "50", "100%"])
        XCTAssertEqual(P.uvAxis(dataMax: 10).labels, ["0", "6", "UV 11"])
        XCTAssertEqual(P.uvAxis(dataMax: 12.4).labels, ["0", "6", "UV 13"])
        XCTAssertEqual(P.wbgtAxis(dataMin: 23, dataMax: 31.6).labels, ["24", "28", "32°C"])
        XCTAssertEqual(P.breakAxis(dataMax: 104).labels, ["0", "50", "100", "150 ft"])
        XCTAssertEqual(P.breakAxis(dataMax: 170).labels, ["0", "50", "100", "150", "200 ft"])
        XCTAssertEqual(P.tideAxis(dataMin: 0.4, dataMax: 7.6).labels, ["0", "4", "8 ft"])
        XCTAssertEqual(P.tideAxis(dataMin: 0.4, dataMax: 9.1).labels, ["0", "4", "8", "12 ft"])
    }

    func testWBGTAxisRangeAndExtension() {
        let base = P.wbgtAxis(dataMin: 23, dataMax: 31.6)
        XCTAssertEqual(base.lower, 22)
        XCTAssertEqual(base.upper, 34)
        let hot = P.wbgtAxis(dataMin: 23, dataMax: 35.2)
        XCTAssertEqual(hot.labels, ["24", "28", "32", "36°C"])
        XCTAssertEqual(hot.upper, 38)
        let cool = P.wbgtAxis(dataMin: 20.5, dataMax: 30)
        XCTAssertEqual(cool.labels, ["20", "24", "28", "32°C"])
        XCTAssertEqual(cool.lower, 18)
        XCTAssertLessThanOrEqual(cool.lower, 20.5)
    }

    func testKjAxisIsFixedFromToken() {
        let axis = P.kjAxis()
        XCTAssertEqual(axis.lower, 0)
        XCTAssertEqual(axis.upper, UILogicKjScale.scaleMax)
        XCTAssertEqual(axis.labels, UILogicKjScale.dayTickLabels)
        XCTAssertEqual(axis.labels.last, UILogicKjScale.tickLabel(UILogicKjScale.scaleMax))
        XCTAssertEqual(axis.ticks.count, axis.labels.count)
    }

    func testKjCapOnlyWhenAboveScale() {
        XCTAssertNil(P.kjCap(hourly: [3.1, nil, 6.2], scaleMax: 10))
        let cap = P.kjCap(hourly: [4, 12.2, nil, 31.0, 18.3], scaleMax: 10)
        XCTAssertEqual(cap?.hour, 3)
        XCTAssertEqual(cap?.label, "▲ 31 kJ")
    }

    // MARK: H/L dodge

    func testDodgeNormalWhenFarFromScrub() {
        XCTAssertEqual(P.pillDodge(scrubHourCenter: 16.5, extremumHour: 9.48, pillTopY: 40, plotTop: 0), .normal)
        XCTAssertEqual(P.pillDodge(scrubHourCenter: 16.5, extremumHour: 15.2, pillTopY: 40, plotTop: 0), .normal)
    }

    func testDodgeRaisesWithinWindow() {
        // L 3:27p with the 4:00p slot scrubbed: |16.5 − 15.45| = 1.05 h.
        let dodge = P.pillDodge(scrubHourCenter: 16.5, extremumHour: 15.45, pillTopY: 60, plotTop: 0)
        XCTAssertEqual(dodge, .raised(by: 14))
        XCTAssertEqual(dodge.yOffset, -14)
        XCTAssertEqual(dodge.opacity, 1)
        XCTAssertEqual(P.pillDodge(scrubHourCenter: 16.5, extremumHour: 15.25, pillTopY: 60, plotTop: 0), .raised(by: 14))
    }

    func testDodgeFadesNearPlotTop() {
        let dodge = P.pillDodge(scrubHourCenter: 9.5, extremumHour: 9.48, pillTopY: 10, plotTop: 0)
        XCTAssertEqual(dodge, .faded(opacity: 0.35))
        XCTAssertEqual(dodge.yOffset, 0)
        XCTAssertEqual(dodge.opacity, 0.35)
    }

    func testDodgeForcedByOverlap() {
        XCTAssertEqual(P.pillDodge(scrubHourCenter: 16.5, extremumHour: 19.0, pillTopY: 60, plotTop: 0, force: true),
                       .raised(by: 14))
    }

    func testOverlapAndNearest() {
        XCTAssertTrue(P.overlaps(x1: 0, y1: 0, w1: 10, h1: 10, x2: 5, y2: 5, w2: 10, h2: 10))
        XCTAssertFalse(P.overlaps(x1: 0, y1: 0, w1: 10, h1: 10, x2: 10, y2: 0, w2: 10, h2: 10))
        XCTAssertEqual(P.nearestIndex(of: [9.48, 15.45, 21.97], to: 16.5), 1)
        XCTAssertNil(P.nearestIndex(of: [], to: 16.5))
    }

    // MARK: Whisker label

    func testWhiskerLabelPrefersRightThenLeft() {
        XCTAssertEqual(P.whiskerLabelX(whiskerX: 250, labelWidth: 49, plotMinX: 36, plotMaxX: 349), 257)
        XCTAssertEqual(P.whiskerLabelX(whiskerX: 320, labelWidth: 49, plotMinX: 36, plotMaxX: 349), 264)
        XCTAssertEqual(P.whiskerLabelY(whiskerTopY: 50, labelHeight: 14, plotHeight: 122), 48)
        XCTAssertEqual(P.whiskerLabelY(whiskerTopY: 0, labelHeight: 14, plotHeight: 122), 1)
    }

    // MARK: Readouts

    func testVisibleReadouts() {
        XCTAssertEqual(P.cloudsReadout(cloudPct: 38, rainPct: 8, uv: 3.2), "38% · 8% · UV 3")
        XCTAssertEqual(P.cloudsReadout(cloudPct: nil, rainPct: 8, uv: nil), "— · 8% · UV —")
        XCTAssertEqual(P.wbgtReadout(sunC: 28.6, shadeC: 25.7), "28.6°C / 25.7°C")
        XCTAssertEqual(P.wbgtReadout(sunC: 28.6, shadeC: nil), "28.6°C / —")
        XCTAssertEqual(P.energyReadout(kj: 7.8), "7.8 kJ")
        XCTAssertEqual(P.energyReadout(kj: nil), "—")
        XCTAssertEqual(P.breakReadout(breakFt: 32, breakerWord: "dump", tideFt: 1.6), "32 ft · dump · tide 1.6 ft")
        XCTAssertEqual(P.breakReadout(breakFt: nil, breakerWord: nil, tideFt: 1.6), "— · — · tide 1.6 ft")
        XCTAssertEqual(P.whiskerLabel(p10: 22, p90: 44), "22–44 ft")
        XCTAssertNil(P.whiskerLabel(p10: nil, p90: 44))
        XCTAssertNil(P.whiskerLabel(p10: 0, p90: 0))
        XCTAssertEqual(P.breakReadout(breakFt: 0, breakerWord: "flat", tideFt: 1.6), "0 ft · flat · tide 1.6 ft")
        XCTAssertEqual(P.breakAccessibilityValue(readout: "32 ft · dump · tide 1.6 ft", whisker: "22–44 ft"),
                       "32 ft · dump · tide 1.6 ft, 22–44 ft")
    }

    // MARK: Spoken summaries (spec section 10 wording)

    func testCloudsSummary() {
        XCTAssertEqual(
            P.cloudsSummary(cloudPct: 38, rainPct: 8, uv: 3, hour: 16, peakUV: 10, peakUVHour: 12),
            "Clouds 38 percent, rain 8 percent, UV index 3 at 4 PM. Peak UV index 10 at noon."
        )
        XCTAssertEqual(P.cloudsAxisSummary(uvTop: 11),
                       "Left axis, clouds and rain, 0 to 100 percent. Right axis, UV index, 0 to 11.")
    }

    func testHeatSummary() {
        let windows = [P.HourSpan(start: 6.25, end: 8.5), P.HourSpan(start: 16 + 40.0 / 60, end: 17)]
        XCTAssertEqual(
            P.heatSummary(sunC: 28.6, shadeC: 25.7, hour: 16, coolWindows: windows),
            "Heat WBGT 28.6 degrees Celsius in sun, 25.7 degrees Celsius in shade at 4 PM. Cool windows 6:15 to 8:30 AM and 4:40 to 5 PM."
        )
        XCTAssertEqual(P.spokenClockRange(start: 11.5, end: 13), "11:30 AM to 1 PM")
        XCTAssertEqual(P.heatAxisSummary(bottomTick: 24, topTick: 32), "Left axis, WBGT, 24 to 32 degrees Celsius.")
    }

    func testEnergySummary() {
        XCTAssertEqual(
            P.energySummary(pinName: "Carrillo east end", kj: 7.8, hour: 16, minKj: 7.1, maxKj: 14.2),
            "Wave energy at Carrillo east end, 7.8 kilojoules at 4 PM. Daylight range 7.1 to 14.2 kilojoules."
        )
        XCTAssertEqual(P.energyAxisSummary(), "Left axis, \(UILogicKjScale.spokenAxis).")
    }

    func testBreakSummary() {
        XCTAssertEqual(
            P.breakSummary(breakFt: 32, breakerSpoken: "shore dump", p10: 22, p90: 44,
                           tideFt: 1.6, hour: 16, tideMark: "Low tide 3:27 PM"),
            "Break distance 32 feet, shore dump, range 22 to 44 feet, tide 1.6 feet at 4 PM. Low tide 3:27 PM."
        )
        XCTAssertEqual(P.breakAxisSummary(breakTop: 150, tideTop: 8),
                       "Left axis, break distance, 0 to 150 feet. Tide, 0 to 8 feet.")
    }

    func testSummariesSurviveMissingValues() {
        XCTAssertEqual(
            P.cloudsSummary(cloudPct: nil, rainPct: nil, uv: nil, hour: 0, peakUV: nil, peakUVHour: nil),
            "Clouds not available, rain not available, UV index not available at midnight."
        )
        XCTAssertEqual(
            P.breakSummary(breakFt: nil, breakerSpoken: nil, p10: nil, p90: nil, tideFt: nil, hour: 12, tideMark: nil),
            "Break distance not available, breaker type not available, tide not available at noon."
        )
    }
}
