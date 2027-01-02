import Foundation
import XCTest
@testable import SamaraCore

/// The Build 5 `Example data` rule (UILogicExampleData) and the IMN notice reader
/// (UILogicOfficialNotices), plus the bundled app fixtures and the published files decoding as
/// `BeachesFile` (read from the repo by path, so a regenerated fixture is checked too).
final class UILogicExampleDataTests: XCTestCase {
    typealias Rule = UILogicExampleData

    func testRealDataWithSolidSourcesIsNotExample() {
        for layer in Rule.Layer.allCases {
            XCTAssertFalse(Rule.isExample(layer, fromFixture: false, sources: .allSolid, incompleteDay: false), "\(layer)")
        }
    }

    func testFixtureIsAlwaysExample() {
        for layer in Rule.Layer.allCases {
            XCTAssertTrue(Rule.isExample(layer, fromFixture: true, sources: .allSolid, incompleteDay: false), "\(layer)")
            XCTAssertTrue(Rule.isExample(layer, fromFixture: true, sources: nil, incompleteDay: false), "\(layer)")
        }
    }

    func testIncompleteDayFlipsEveryLayer() {
        for layer in Rule.Layer.allCases {
            XCTAssertTrue(Rule.isExample(layer, fromFixture: false, sources: .allSolid, incompleteDay: true), "\(layer)")
        }
    }

    func testNoFileIsNotExample() {
        XCTAssertFalse(Rule.isExample(.history, fromFixture: false, sources: nil, incompleteDay: false))
    }

    private func flipped(_ flags: Rule.SourceFlags) -> Set<Rule.Layer> {
        Set(Rule.Layer.allCases.filter { Rule.isExample($0, fromFixture: false, sources: flags, incompleteDay: false) })
    }

    func testMarineDownFlipsWaveLayersOnly() {
        let expected: Set<Rule.Layer> = [.energy, .breakTide, .map, .history]
        XCTAssertEqual(flipped(Rule.SourceFlags(marineOK: false)), expected)
        XCTAssertEqual(flipped(Rule.SourceFlags(marineGridChanged: true)), expected)
    }

    func testWeatherDownFlipsWeatherLayersOnly() {
        XCTAssertEqual(flipped(Rule.SourceFlags(weatherOK: false)), [.cloudsRainUV, .wbgt, .wind])
    }

    func testTidesDownFlipsBreakTideOnly() {
        XCTAssertEqual(flipped(Rule.SourceFlags(tidesOK: false)), [.breakTide])
    }

    // MARK: Published files

    private func repoFile(_ path: String) -> URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }  // Tests/SamaraCoreTests/<file> → repo
        return url.appendingPathComponent(path)
    }

    private func decode(_ path: String) throws -> BeachesFile {
        let url = repoFile(path)
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("\(path) not in this checkout") }
        return try BeachesFile.decode(Data(contentsOf: url))
    }

    func testSourceFlagsFromPublishedFilesAreSolid() throws {
        for path in ["docs/beaches.json", "docs/history/beaches-history.json"] {
            let file = try decode(path)
            let flags = Rule.SourceFlags(file.sources)
            XCTAssertEqual(flipped(flags), [], "\(path) sources \(flags)")
        }
    }

    // MARK: Bundled app fixtures (ios/SamaraConditions/Resources)

    func testForecastFixtureKeepsTheUITestStory() throws {
        let file = try decode("ios/SamaraConditions/Resources/beaches-v2.fixture.json")
        XCTAssertEqual(file.kind, .forecast)
        XCTAssertEqual(file.days.map(\.date), (2...8).map { String(format: "2027-01-%02d", $0) })
        XCTAssertNotNil(file.week)
        XCTAssertEqual(file.pins.map { $0.number }, [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(file.pin("P6")?.shortName, "Car E")
        XCTAssertTrue(file.days.allSatisfy(\.complete))
        XCTAssertEqual(Rule.SourceFlags(file.sources), .allSolid)
        XCTAssertTrue(file.sources.marine.provider.contains("example data"))

        let jan2 = try XCTUnwrap(file.day("2027-01-02"))
        let p6 = try XCTUnwrap(jan2.pin("carrillo_east"))
        let dumps = p6.breakerType.indices.filter { p6.breakerType[$0] == .shoreDump }
        XCTAssertEqual(dumps, [15, 16, 17, 18], "pin 6 dumps at 4 PM, for 4 hours")
        XCTAssertNotEqual(p6.breakerType[10], .shoreDump, "no dump at 10 AM")
        XCTAssertEqual(p6.summary.dumpHours, 4)
        XCTAssertEqual(p6.kj[20], 31.0, "night value above the fixed scale")
        let daylight = try XCTUnwrap(UILogicKjScale.daylightRange(p6.kj))
        XCTAssertLessThan(daylight.max, 31.0, "the 20:00 value stays out of the daylight peak")
        XCTAssertGreaterThan(31.0, UILogicKjScale.scaleMax, "31 kJ must be off the fixed scale (cap label)")
        XCTAssertTrue(jan2.tideExtrema.contains { $0.kind == .low && CostaRica.clock($0.time) == "4:28p" })
        XCTAssertEqual(try XCTUnwrap(file.day("2027-01-05")).pin("carrillo_west")?.breakerType[13], .surging)
    }

    func testHistoryFixtureCoversDec5ThroughToday() throws {
        let file = try decode("ios/SamaraConditions/Resources/beaches-history.fixture.json")
        XCTAssertEqual(file.kind, .history)
        XCTAssertNil(file.week)
        XCTAssertGreaterThanOrEqual(file.days.count, 28)
        XCTAssertEqual(file.firstDate, "2026-12-05")
        XCTAssertEqual(file.lastDate, "2027-01-02")
        XCTAssertNotNil(file.day("2026-12-31"))
        XCTAssertNotNil(file.day("2027-01-01"))
        let dec9 = try XCTUnwrap(file.day("2026-12-09")?.pin("samara_north"))
        XCTAssertEqual(dec9.breakerType[1], .flat)
        XCTAssertNil(dec9.breakFt[1], "contract: no break distance when flat")
        let dec19 = try XCTUnwrap(file.day("2026-12-19")?.pin("carrillo_east"))
        XCTAssertEqual(try XCTUnwrap(UILogicKjScale.daylightRange(dec19.kj)).max, 12.5, accuracy: 0.01)
    }

    // MARK: IMN notices (docs/conditions.json)

    func testNoticesFromConditionsJSON() throws {
        let json = """
        {"schema_version":1,"feeds":{"imn":{"as_of":"2027-01-02T04:00:00-06:00","ok":true,"source":"IMN"}},
         "alerts":[{"title":"Aviso","summary":"Texto","url":"https://www.imn.ac.cr/","expires":null}],
         "days":[{"something":"the notice reader does not need"}]}
        """
        let notices = try XCTUnwrap(UILogicOfficialNotices.decode(Data(json.utf8)))
        XCTAssertTrue(notices.imnOK)
        XCTAssertEqual(notices.alerts.map(\.title), ["Aviso"])
    }

    func testNoticesMissingFlagIsNotOK() throws {
        let notices = try XCTUnwrap(UILogicOfficialNotices.decode(Data(#"{"alerts":[]}"#.utf8)))
        XCTAssertFalse(notices.imnOK)
        XCTAssertEqual(notices.alerts, [])
    }

    func testNoticesGarbageIsNil() {
        XCTAssertNil(UILogicOfficialNotices.decode(Data("not json".utf8)))
        XCTAssertNil(UILogicOfficialNotices.decode(Data("[1,2]".utf8)))
        XCTAssertEqual(UILogicOfficialNotices.Notices.unavailable, UILogicOfficialNotices.Notices(alerts: [], imnOK: false))
    }

    func testPublishedConditionsJSONGivesNotices() throws {
        let url = repoFile("docs/conditions.json")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("docs/conditions.json missing") }
        XCTAssertNotNil(UILogicOfficialNotices.decode(try Data(contentsOf: url)))
    }
}
