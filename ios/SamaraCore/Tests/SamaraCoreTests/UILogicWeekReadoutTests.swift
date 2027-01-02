import XCTest
@testable import SamaraCore

final class UILogicWeekReadoutTests: XCTestCase {
    typealias R = UILogicWeekReadout

    // MARK: Scales

    func testFeetAxisTop() {
        XCTAssertEqual(R.feetAxisTop(maxFeet: nil), 100)
        XCTAssertEqual(R.feetAxisTop(maxFeet: 84), 100)
        XCTAssertEqual(R.feetAxisTop(maxFeet: 100), 100)
        XCTAssertEqual(R.feetAxisTop(maxFeet: 101), 150)
        XCTAssertEqual(R.feetAxisTop(maxFeet: 150), 150)
        XCTAssertEqual(R.feetAxisTop(maxFeet: 162), 200)
    }

    func testUVAndHeatTops() {
        XCTAssertEqual(R.uvAxisTop(maxUV: 10), 11)
        XCTAssertEqual(R.uvAxisTop(maxUV: 12.3), 13)
        XCTAssertEqual(R.uvAxisTop(maxUV: nil), 11)
        XCTAssertEqual(R.heatDomainTop(maxC: 32.0), 34)
        XCTAssertEqual(R.heatDomainTop(maxC: 35.2), 36)
    }

    func testKjScaleIsFixedToken() {
        // Derived from the token, so a new scaleMax needs no edit here.
        let top = UILogicKjScale.number(UILogicKjScale.scaleMax)
        XCTAssertEqual(UILogicKjScale.weekTopTickLabel, "\(top) kJ")
        XCTAssertTrue(R.wavesAxisSummary(feetTop: 150).hasSuffix("0 to \(top) kilojoules."))
    }

    func testWbgtBands() {
        XCTAssertEqual(R.wbgtBand(24.0), 0)
        XCTAssertEqual(R.wbgtBand(25.7), 1)
        XCTAssertEqual(R.wbgtBand(27.8), 1)
        XCTAssertEqual(R.wbgtBand(27.9), 2)
        XCTAssertEqual(R.wbgtBand(30.0), 2)
        XCTAssertEqual(R.wbgtBand(30.1), 3)
        XCTAssertEqual(R.wbgtBand(33), 3)
    }

    func testTicksCarryUnits() {
        XCTAssertEqual(R.feetTopTick(100), "100 ft")
        XCTAssertEqual(R.feetTopTick(150), "150 ft")
        XCTAssertEqual(R.uvTopTick(11), "UV 11")
        XCTAssertEqual(R.heatTick(32), "32°C")
        XCTAssertEqual(R.heatTick(24), "24°C")
        XCTAssertEqual(R.percentTopTick, "100%")
        XCTAssertEqual(R.bottomTick, "0")
        XCTAssertEqual(R.rainHeader(uvTop: 11), "Clouds · Rain (%) & UV (0–11)")
    }

    // MARK: Readouts

    func testWavesTouchedAndCompact() {
        let touched = R.waves(kj: 3.9, feet: 32, breaker: "shoreDump", touched: true)
        XCTAssertEqual(touched.text(.normal), "3.9 kJ · 32 ft · ▲ dump")
        XCTAssertEqual(touched.text(.tight), "3.9 kJ 32 ft ▲ dump")
        XCTAssertEqual(touched.text(.stacked), "3.9 kJ\n32 ft\n▲ dump")
        XCTAssertTrue(touched.isDump)

        let other = R.waves(kj: 3.7, feet: 40, breaker: "shoreDump", touched: false)
        XCTAssertEqual(other.text(.normal), "3.7 kJ · 40 ft")
        XCTAssertEqual(other.text(.tight), "3.7 kJ 40 ft")
        XCTAssertFalse(other.isDump)

        XCTAssertEqual(R.waves(kj: 2.5, feet: 84, breaker: "spilling", touched: true).text(.normal), "2.5 kJ · 84 ft · spill")
        XCTAssertEqual(R.waves(kj: 3.8, feet: 60, breaker: "plunging", touched: true).text(.normal), "3.8 kJ · 60 ft · plunge")
    }

    func testWavesMissingValuesKeepOtherUnits() {
        XCTAssertEqual(R.waves(kj: nil, feet: 40, breaker: nil, touched: false).text(.normal), "— · 40 ft")
        XCTAssertEqual(R.waves(kj: 3.1, feet: nil, breaker: nil, touched: true).text(.normal), "3.1 kJ · — · —")
    }

    func testHeatReadout() {
        XCTAssertEqual(R.heat(sun: 28.6, shade: 25.7).text(.normal), "28.6°C / 25.7°C")
        XCTAssertEqual(R.heat(sun: 28.1, shade: 25.6).text(.tight), "28.1°C 25.6°C")
        XCTAssertEqual(R.heat(sun: nil, shade: 25.6).text(.normal), "— / 25.6°C")
    }

    func testRainReadout() {
        XCTAssertEqual(R.rainUV(cloud: 38, rain: 8, uv: 3).text(.normal), "38% · 8% · UV 3")
        XCTAssertEqual(R.rainUV(cloud: 26, rain: 0, uv: 4).text(.tight), "26% 0% UV 4")
        XCTAssertEqual(R.rainUV(cloud: 26, rain: nil, uv: nil).text(.normal), "26% · — · UV —")
    }

    func testBreakerWordsOnly() {
        XCTAssertEqual(R.breakerWord("spilling"), "spill")
        XCTAssertEqual(R.breakerWord("plunging"), "plunge")
        XCTAssertEqual(R.breakerWord("shore_dump"), "▲ dump")
        XCTAssertEqual(R.breakerWord("flat"), "flat")
        XCTAssertEqual(R.waves(kj: 2.1, feet: 0, breaker: "flat", touched: true).text(.normal), "2.1 kJ · 0 ft · flat")
        XCTAssertEqual(R.waves(kj: 3.0, feet: 12, breaker: "surging", touched: true).text(.normal), "3.0 kJ · 12 ft · surging")
        XCTAssertNil(R.breakerWord(nil))
    }

    // MARK: Placement

    func testPlacementPrefersLeftNormal() {
        let p = R.placePill(hairlineX: 200, normalWidth: 100, tightWidth: 80, plotLeft: 40, plotRight: 300)
        XCTAssertEqual(p, R.Placement(side: .left, variant: .normal, originX: 94, fits: true))
    }

    func testPlacementFlipsBeforeShortening() {
        let p = R.placePill(hairlineX: 90, normalWidth: 100, tightWidth: 40, plotLeft: 40, plotRight: 300)
        XCTAssertEqual(p, R.Placement(side: .right, variant: .normal, originX: 96, fits: true))
    }

    func testPlacementDropsSeparatorsWhenNeitherSideFits() {
        // 120 pt plot, hairline in the middle: 54 pt each side.
        let p = R.placePill(hairlineX: 100, normalWidth: 70, tightWidth: 50, plotLeft: 40, plotRight: 160)
        XCTAssertEqual(p, R.Placement(side: .left, variant: .tight, originX: 44, fits: true))
    }

    func testPlacementTightFlips() {
        let p = R.placePill(hairlineX: 60, normalWidth: 130, tightWidth: 90, plotLeft: 40, plotRight: 160)
        XCTAssertEqual(p, R.Placement(side: .right, variant: .tight, originX: 66, fits: true))
    }

    func testPlacementStackedInAccessibility() {
        let p = R.placePill(hairlineX: 100, normalWidth: 150, tightWidth: 120, stackedWidth: 50,
                            plotLeft: 40, plotRight: 160)
        XCTAssertEqual(p, R.Placement(side: .left, variant: .stacked, originX: 44, fits: true))
    }

    func testPlacementClampsWithoutTruncating() {
        let p = R.placePill(hairlineX: 100, normalWidth: 150, tightWidth: 120, plotLeft: 40, plotRight: 160)
        XCTAssertEqual(p.variant, .tight)
        XCTAssertFalse(p.fits)
        XCTAssertEqual(p.originX, 40)
        let right = R.placePill(hairlineX: 60, normalWidth: 150, tightWidth: 100, plotLeft: 40, plotRight: 160)
        XCTAssertEqual(right.side, .right)
        XCTAssertEqual(right.originX, 60)
    }

    func testChipCenter() {
        XCTAssertEqual(R.chipCenterX(hairlineX: 10, totalWidth: 390), 30)
        XCTAssertEqual(R.chipCenterX(hairlineX: 380, totalWidth: 390), 360)
        XCTAssertEqual(R.chipCenterX(hairlineX: 200, totalWidth: 390), 200)
    }

    // MARK: Left column and daily summaries

    func testLeftColumnStrings() {
        XCTAssertEqual(R.kjRangeText(min: 4.2, max: 7.4), "4–7 kJ")
        XCTAssertEqual(R.kjRangeText(min: nil, max: 7.4), "—")
        XCTAssertEqual(R.dumpBadge(hours: 4), "▲ 4h")
        XCTAssertNil(R.dumpBadge(hours: 0))
        XCTAssertEqual(R.cloudRainText(cloud: 38, rain: 8), "38% · 8%")
    }

    func testDailySummaries() {
        XCTAssertEqual(R.wavesDailyText(minKj: 7, peakKj: 14, dumpHours: 4), "7–14 kJ, ▲ 4h")
        XCTAssertEqual(R.wavesDailyText(minKj: 3, peakKj: 5, dumpHours: 0), "3–5 kJ")
        XCTAssertEqual(R.wavesDailySpoken(minKj: 7, peakKj: 14, dumpHours: 1),
                       "daylight range 7 to 14 kilojoules, shore dump 1 hour")
        XCTAssertEqual(R.heatDailyText(peakSun: 31.6, coolStart: 6.25, coolEnd: 8.5), "31.6°C, 6:15–8:30a")
        XCTAssertEqual(R.heatDailySpoken(peakSun: 31.6, coolStart: 6.25, coolEnd: 8.5),
                       "peak WBGT 31.6 degrees Celsius in sun, cool window 6:15 AM to 8:30 AM")
        XCTAssertEqual(R.rainDailyText(peakCloud: 38, peakRain: 8, peakUV: 10), "38% · 8%, UV 10")
        XCTAssertEqual(R.rainDailySpoken(peakCloud: 38, peakRain: 8, peakUV: 10),
                       "peak clouds 38 percent, peak rain 8 percent, peak UV index 10")
    }

    // MARK: VoiceOver, one per tab

    func testSpokenWavesRow() {
        let sentence = R.spokenWaves(day: "Saturday January 2", hour: 16, kj: 3.9, feet: 32, breaker: "shoreDump")
        XCTAssertEqual(sentence, "Saturday January 2 at 4 PM, 3.9 kilojoules, breaks 32 feet out, shore dump")
        XCTAssertEqual(
            R.spokenWaves(day: "Sunday January 3", hour: 15, kj: 3.7, feet: 40, breaker: "plunging"),
            "Sunday January 3 at 3 PM, 3.7 kilojoules, breaks 40 feet out, plunging"
        )
        XCTAssertEqual(
            R.rowLabel(sentence: sentence, axisSummary: R.wavesAxisSummary(feetTop: 100)),
            "Saturday January 2 at 4 PM, 3.9 kilojoules, breaks 32 feet out, shore dump. "
                + "Left axis, break distance, 0 to 100 feet. Right axis, \(UILogicKjScale.spokenAxis)."
        )
    }

    func testSpokenHeatRow() {
        XCTAssertEqual(
            R.spokenHeat(day: "Saturday January 2", hour: 16, sun: 28.6, shade: 25.7),
            "Saturday January 2 at 4 PM, WBGT 28.6 degrees Celsius in sun, 25.7 degrees Celsius in shade"
        )
        XCTAssertEqual(R.heatAxisSummary(), "Left axis, WBGT, 24 to 32 degrees Celsius.")
    }

    func testSpokenRainRow() {
        XCTAssertEqual(
            R.spokenRainUV(day: "Saturday January 2", hour: 16, cloud: 38, rain: 8, uv: 3),
            "Saturday January 2 at 4 PM, clouds 38 percent, rain 8 percent, UV index 3"
        )
        XCTAssertEqual(
            R.rainAxisSummary(uvTop: 11),
            "Left axis, clouds and rain chance, 0 to 100 percent. Right axis, UV index, 0 to 11."
        )
    }

    func testSpokenMissingValues() {
        XCTAssertEqual(
            R.spokenWaves(day: "Monday January 4", hour: 0, kj: nil, feet: nil, breaker: nil),
            "Monday January 4 at midnight, wave energy not available, break distance not available"
        )
    }

    func testNoBannedWords() {
        let strings = [
            R.waves(kj: 3, feet: 30, breaker: "spilling", touched: true).text(.normal),
            R.wavesDailySpoken(minKj: 1, peakKj: 2, dumpHours: 0),
            R.heatHeader, R.rainHeader(uvTop: 11), R.sunsetKey,
        ]
        for text in strings {
            for banned in ["calm", "normal", "big", "Scrub", "Low tide only"] {
                XCTAssertFalse(text.contains(banned), "\(text) contains \(banned)")
            }
        }
    }
}
