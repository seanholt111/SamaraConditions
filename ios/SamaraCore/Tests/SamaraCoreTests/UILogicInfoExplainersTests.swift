import Foundation
import XCTest
@testable import SamaraCore

/// The `i` sheet explainers: wording rules, units, and the numbers re-derived from the model.
final class UILogicInfoExplainersTests: XCTestCase {
    private typealias Info = UILogicInfoExplainers
    private typealias F = UILogicInfoExplainers.Figures

    private var everything: [String] {
        Info.allVisibleStrings(dropBoxConfigured: false)
            + Info.allVisibleStrings(dropBoxConfigured: true)
            + Info.allSpokenStrings
            + Info.allVisibleStrings(dropBoxConfigured: false).map(Info.spoken)
    }

    // MARK: (a) wording rules

    func testNoProvisionalOrJargonWords() {
        let banned = ["confirm", "TBC", "tbc", "hindcast", "Hindcast", "MAE", "RMSE", "PCHIP", "Iribarren", "Build 5"]
        for text in everything {
            for word in banned {
                XCTAssertFalse(text.contains(word), "'\(word)' in: \(text)")
            }
        }
    }

    func testNoRatingWordsOrTilde() {
        // Same whole-word rule as the UI tests' banned-strings check, plus no "~" hedging in copy.
        for text in everything {
            for word in ["calm", "normal", "big", "Scrub", "Low tide only"] {
                let pattern = "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b"
                XCTAssertNil(text.range(of: pattern, options: .regularExpression), "'\(word)' in: \(text)")
            }
            XCTAssertFalse(text.contains("~"), "tilde in: \(text)")
        }
    }

    func testNoFamilyWording() {
        for text in everything {
            // People's names are checked by the pre-merge grep, not listed here, so the repo holds none.
            for word in ["boys", "family", "kids' names"] {
                XCTAssertFalse(text.contains(word), "'\(word)' in: \(text)")
            }
        }
    }

    func testFieldNotesRowIsTruthful() {
        let local = Info.referenceRows(dropBoxConfigured: false).first { $0.id == "info-ref-notes" }
        XCTAssertEqual(local?.value, "Saved on this phone (no iCloud)")
        let remote = Info.referenceRows(dropBoxConfigured: true).first { $0.id == "info-ref-notes" }
        XCTAssertEqual(remote?.value, "Phone, then private drop-box (no iCloud)")
        for row in Info.referenceRows(dropBoxConfigured: false) {
            XCTAssertFalse(row.value.contains("Worker"), row.value)
        }
        XCTAssertEqual(Info.referenceRows(dropBoxConfigured: false).count, 5)
    }

    func testExampleBadgeNoteNamesTheThreeCases() {
        let note = Info.exampleBadgeNote
        XCTAssertTrue(note.contains("sample data"))
        XCTAssertTrue(note.contains("feed"))
        XCTAssertTrue(note.contains("incomplete"))
        XCTAssertFalse(note.contains("placeholder"))
    }

    // MARK: Structure

    func testSectionsAndIdentifiers() {
        XCTAssertEqual(Info.waves.sections.map(\.id), (1...7).map { "explainer-waves-\($0)" })
        XCTAssertEqual(Info.heat.sections.map(\.id), (1...4).map { "explainer-heat-\($0)" })
        XCTAssertEqual(Info.waves.id, "explainer-waves")
        XCTAssertEqual(Info.heat.id, "explainer-heat")
        var ids: [String] = []
        for page in Info.pages {
            for section in page.sections {
                ids.append(section.id)
                ids += section.rows.map(\.id) + section.stats.map(\.id) + section.days.map(\.id) + section.bands.map(\.id)
            }
        }
        XCTAssertEqual(Set(ids).count, ids.count, "duplicate accessibility ids")
        let assets = Info.pages.flatMap { $0.sections.compactMap { $0.diagram?.asset } }
        XCTAssertEqual(assets, ["InfoBaySwell", "InfoReefTide", "InfoSlopeBreakers", "InfoCoverage", "InfoHeatParts", "InfoSunShade"])
        XCTAssertEqual(Info.heat.sections[2].bands.count, 5)
    }

    // MARK: (b) numbers re-derived from the model

    private struct Parity: Decodable {
        struct Case: Decodable {
            struct Expect: Decodable {
                var kj: [Double?]
                var break_m: [Double?]
                var breaker_type: [String]
                var kj_ref_daily: Double
            }
            var pin: String
            var date: String
            var times: [String]
            var expect: Expect
        }
        var cases: [Case]
    }

    private func parityCase(_ pin: String, _ date: String) throws -> Parity.Case {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "beach-parity", withExtension: "json"))
        let file = try JSONDecoder().decode(Parity.self, from: Data(contentsOf: url))
        return try XCTUnwrap(file.cases.first { $0.pin == pin && $0.date == date }, "\(pin) \(date)")
    }

    private func hourIndex(_ c: Parity.Case, _ hour: Int) throws -> Int {
        let stamp = String(format: "%@T%02d:00", c.date, hour)
        return try XCTUnwrap(c.times.firstIndex(of: stamp), stamp)
    }

    private func daylight(_ c: Parity.Case) throws -> [Int] {
        try (6...18).map { try hourIndex(c, $0) }
    }

    func testDec31SamaraTownMatchesModel() throws {
        let c = try parityCase("samara_town", "2026-12-31")
        XCTAssertEqual(Info.kj(c.expect.kj_ref_daily), Info.kj(F.dec31TownDailyKj))
        XCTAssertEqual(Info.kj(c.expect.kj_ref_daily), "3.3 kJ")
        XCTAssertEqual(c.expect.kj_ref_daily, F.dec31TownDailyKj, accuracy: 0.0001)

        let low = try XCTUnwrap(c.expect.kj[try hourIndex(c, F.dec31TownLowHour)])
        XCTAssertEqual(low, F.dec31TownLowKj, accuracy: 0.0001)
        XCTAssertEqual(Info.kj(low), "1.9 kJ")
        let high = try XCTUnwrap(c.expect.kj[try hourIndex(c, F.dec31TownHighHour)])
        XCTAssertEqual(high, F.dec31TownHighKj, accuracy: 0.0001)
        XCTAssertEqual(Info.kj(high), "6.6 kJ")

        let hours = try daylight(c)
        XCTAssertTrue(hours.allSatisfy { c.expect.breaker_type[$0] == "spilling" }, "spilling 06–18")
        let feet = hours.compactMap { c.expect.break_m[$0] }.map { $0 / 0.3048 }
        XCTAssertEqual(Int(try XCTUnwrap(feet.min()).rounded()), F.dec31TownBreakNearFt)
        XCTAssertEqual(Int(try XCTUnwrap(feet.max()).rounded()), F.dec31TownBreakFarFt)
    }

    func testJan1CarrilloEastMatchesModel() throws {
        let c = try parityCase("carrillo_east", "2027-01-01")
        XCTAssertEqual(c.expect.kj_ref_daily, F.jan1EastDailyKj, accuracy: 0.0001)
        XCTAssertEqual(Info.kj(c.expect.kj_ref_daily), "5.1 kJ")

        let hours = try daylight(c)
        let kjs: [Double] = hours.compactMap { c.expect.kj[$0] }
        let minKj = try XCTUnwrap(kjs.min())
        XCTAssertEqual(minKj, F.jan1EastLowKj, accuracy: 0.0001, "lowest daylight hour is the 4 pm low tide")
        XCTAssertEqual(try XCTUnwrap(c.expect.kj[try hourIndex(c, F.jan1EastLowHour)]), minKj, accuracy: 1e-9)
        XCTAssertEqual(Info.kj(minKj), "3.7 kJ")

        XCTAssertTrue(hours.allSatisfy { c.expect.breaker_type[$0] == "plunging" }, "plunging 06–18")
        let feet = hours.compactMap { c.expect.break_m[$0] }.map { $0 / 0.3048 }
        XCTAssertEqual(Int(try XCTUnwrap(feet.min()).rounded()), F.jan1EastBreakNearFt)
        XCTAssertEqual(Int(try XCTUnwrap(feet.max()).rounded()), F.jan1EastBreakFarFt)
    }

    /// Part 2 is not in the parity fixture, so run the Swift beach model (which the parity test
    /// pins to the pipeline) on the same December swell at the two table tides.
    func testReefTideValuesMatchModel() throws {
        let pin = try XCTUnwrap(BeachModel.loadBundledPins().first { $0.key == "samara_town" })
        let trains = WaveModelTrains(
            swell: WaveTrain(h: [F.swellPrimaryM], t: [F.swellPrimaryS], dir: [Double(F.swellPrimaryFromDeg)]),
            swell2: WaveTrain(h: [F.swellSecondaryM], t: [F.swellSecondaryS], dir: [Double(F.swellSecondaryFromDeg)]),
            windsea: WaveTrain(h: [nil], t: [nil], dir: [nil])
        )
        let low = try XCTUnwrap(BeachModel.run(pin: pin, trains: trains, tideTableFt: [F.lowTideTableFt], draws: nil).kj[0])
        let high = try XCTUnwrap(BeachModel.run(pin: pin, trains: trains, tideTableFt: [F.highTideTableFt], draws: nil).kj[0])
        XCTAssertEqual(high, F.reefHighTideKj, accuracy: 0.001)
        // 1.7100 at exactly 0.9 ft; the pinned 1.7165 is the pipeline's value (a 0.93 ft table tide).
        XCTAssertEqual(low, F.reefLowTideKj, accuracy: 0.01)
        XCTAssertEqual(Info.kj(low), Info.kj(F.reefLowTideKj))
        XCTAssertEqual(Info.kj(high), Info.kj(F.reefHighTideKj))
    }

    /// The text, the VoiceOver sentence and the rounding all carry the same two numbers.
    func testReefTideValuesEverywhere() {
        XCTAssertEqual(Info.kj(F.reefLowTideKj), "1.7 kJ")
        XCTAssertEqual(Info.kj(F.reefHighTideKj), "5.3 kJ")
        let section = Info.waves.sections[1]
        let text = section.body.joined(separator: " ")
        XCTAssertTrue(text.contains("about **1.7 kJ**"), text)
        XCTAssertTrue(text.contains("about **5.3 kJ**"), text)
        XCTAssertFalse(text.contains("5.4"), text)
        let voice = section.diagram?.voiceOver ?? ""
        XCTAssertTrue(voice.contains("about 1.7 kilojoules"), voice)
        XCTAssertTrue(voice.contains("about 5.3 kilojoules"), voice)
        XCTAssertLessThan(F.reefLowTideKj, F.reefHighTideKj, "reef cap: less energy at low tide")
    }

    func testCheckedDayStrings() {
        let days = Info.waves.sections[6].days
        XCTAssertEqual(days.map(\.pill), ["3.3 kJ · spilling", "5.1 kJ · plunging"])
        XCTAssertTrue(days[0].body.contains("81–127 ft"))
        XCTAssertTrue(days[0].body.contains("6.6 kJ at 9 am"))
        XCTAssertTrue(days[0].body.contains("1.9 kJ at 3 pm"))
        XCTAssertTrue(days[0].body.contains("33–35 km/h"))
        XCTAssertTrue(days[1].body.contains("55–73 ft"))
        XCTAssertTrue(days[1].body.contains("about 4 pm"))
        XCTAssertTrue(days[1].body.contains("(3.7 kJ)"))
    }

    // MARK: (c) units

    func testFormattedStringsCarryUnits() {
        let waves = Info.waves.sections
        XCTAssertTrue(waves[1].body[0].contains("2,850–3,450 ft"))
        XCTAssertTrue(waves[2].after[0].contains("8.3 ft"))
        XCTAssertTrue(waves[2].after[0].contains("6.5 ft"))
        XCTAssertTrue(waves[4].rows[1].value.contains("50 km"))
        XCTAssertTrue(waves[4].rows[1].value.contains("8 cm"))
        XCTAssertTrue(waves[5].stats[1].caption.contains("1,000 km"))
        XCTAssertTrue(Info.waves.intro.contains("1,000 km"))
        for day in waves[6].days {
            XCTAssertTrue(day.pill.contains(" kJ"), day.pill)
            XCTAssertTrue(day.body.contains(" ft "), day.body)
        }
        let heat = Info.heat.sections
        XCTAssertTrue(heat[1].body[0].contains("3–5°C"))
        XCTAssertTrue(heat[1].body[1].contains("27.9°C"))
        for band in heat[2].bands {
            XCTAssertTrue(band.range.contains("°C"), band.range)
        }
        XCTAssertTrue(Info.heatCard.summary.contains("3–5°C"))
        XCTAssertTrue(Info.wavesCard.summary.contains("3.7%"))
        XCTAssertTrue(Info.waves.sections[1].footnote?.contains("0.70 m") ?? false)
        XCTAssertTrue(Info.waves.sections[1].footnote?.contains("8.8 s") ?? false)
        XCTAssertTrue(Info.waves.sections[1].footnote?.contains("0.9 ft") ?? false)
    }

    func testSpokenUnits() {
        XCTAssertEqual(Info.spoken("about **1.7 kJ** at low tide"), "about 1.7 kilojoules at low tide")
        XCTAssertEqual(Info.spoken("Modeled 81–127 ft out"), "Modeled 81 to 127 feet out")
        XCTAssertEqual(Info.spoken("Winds 33–35 km/h."), "Winds 33 to 35 kilometers per hour.")
        XCTAssertEqual(Info.spoken("1:65 — 65 ft across for every 1 ft down"), "1 in 65 — 65 feet across for every 1 foot down")
        XCTAssertEqual(Info.spoken("< 25.7°C (< 78.3°F)"), "under 25.7 degrees Celsius (under 78.3 degrees Fahrenheit)")
        XCTAssertEqual(Info.spoken("32.3°C+ (90.1°F+)"), "32.3 degrees Celsius and above (90.1 degrees Fahrenheit and above)")
        XCTAssertEqual(Info.spoken("about 0.78× the table"), "about 0.78 times the table")
        XCTAssertEqual(Info.spoken("3.7%"), "3.7 percent")
        XCTAssertEqual(Info.spoken("UV ≥ 3"), "UV index at least 3")
        XCTAssertEqual(Info.spoken("faces 157°"), "faces 157 degrees")
        XCTAssertEqual(Info.spoken("0.70 m every 8.8 s"), "0.70 meters every 8.8 seconds")
        // Nothing spoken keeps a bare unit abbreviation.
        for text in Info.allVisibleStrings(dropBoxConfigured: false).map(Info.spoken) {
            for unit in [" kJ", " ft", "km/h", "°C", "°F", " cm"] {
                XCTAssertFalse(text.contains(unit), "'\(unit)' left in spoken: \(text)")
            }
        }
        for text in Info.allSpokenStrings {
            XCTAssertFalse(text.contains(" kJ"), text)
            XCTAssertFalse(text.contains(" ft"), text)
        }
    }
}

