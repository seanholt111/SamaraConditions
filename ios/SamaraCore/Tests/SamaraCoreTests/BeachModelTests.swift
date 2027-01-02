import Foundation
import XCTest
@testable import SamaraCore

/// Parity of the Swift per-beach wave model with the Python review model
/// (analysis/wave-review/breaking), via Resources/beach-parity.json.
final class BeachModelTests: XCTestCase {
    // MARK: parity fixture

    struct ParityFile: Decodable {
        var seed: Int
        var cases: [Case]
    }

    struct Case: Decodable {
        struct Train: Decodable { var h: [Double?]; var t: [Double?]; var dir: [Double?] }
        struct Expect: Decodable {
            var kj, kj_offshore, breaker_m, break_m, break_m_p10, break_m_p90, iribarren: [Double?]
            var breaker_type: [String]
            var kj_ref_daily: Double
        }
        var pin: String
        var date: String
        var times: [String]
        var tide_table_ft: [Double?]
        var trains: [String: Train]
        var expect: Expect

        var modelTrains: WaveModelTrains {
            func w(_ k: String) -> WaveTrain {
                let t = trains[k]!
                return WaveTrain(h: t.h, t: t.t, dir: t.dir)
            }
            return WaveModelTrains(swell: w("swell"), swell2: w("swell2"), windsea: w("windsea"))
        }
    }

    static func parity() throws -> ParityFile {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "beach-parity", withExtension: "json"))
        return try JSONDecoder().decode(ParityFile.self, from: Data(contentsOf: url))
    }

    static func pin(_ key: String) throws -> WaveModelPin {
        try XCTUnwrap(BeachModel.loadBundledPins().first { $0.key == key })
    }

    // MARK: data files

    func testDecodeBundledPinsAndDraws() throws {
        let file = try BeachModel.loadBundledPinsFile()
        XCTAssertEqual(file.pins.map(\.id), ["P1", "P2", "P3", "P4", "P5", "P6"])
        XCTAssertEqual(file.pins.map(\.key), ["samara_north", "samara_town", "samara_south",
                                              "carrillo_west", "carrillo_middle", "carrillo_east"])
        XCTAssertEqual(file.reference.tideTableM, 1.4)
        XCTAssertEqual(file.pins[0].profile.segmentsTable?.count, 2)
        let draws = try BeachModel.loadBundledDraws()
        XCTAssertEqual(draws.n, 400)
        XCTAssertEqual(draws.seed, 20270101)
        XCTAssertEqual(draws.common.tideScale.count, 400)
        XCTAssertEqual(draws.common.reefGamma.count, 400)
        for p in file.pins {
            let d = try XCTUnwrap(draws.pins[p.key])
            XCTAssertEqual(d.kLocal.count, 400)
            XCTAssertEqual(d.subFactor.count, 400)
            XCTAssertEqual(d.reefCrestM.count, 400)
            XCTAssertEqual(d.normalNoiseDeg.count, 400)
        }
    }

    /// The bundled copies must stay byte-identical to the pipeline's data files.
    func testBundledDataMatchesPipelineCopies() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let dataDir = root.appendingPathComponent("pipeline/src/samara/beach/data")
        for (bundled, source) in [("beach-pins", "pins.json"), ("beach-draws", "draws.json")] {
            let src = dataDir.appendingPathComponent(source)
            guard FileManager.default.fileExists(atPath: src.path) else {
                throw XCTSkip("pipeline data not present at \(src.path)")
            }
            XCTAssertEqual(try BeachModel.bundled(bundled), try Data(contentsOf: src),
                           "Sources/SamaraCore/Resources/\(bundled).json differs from pipeline/.../\(source); copy it again")
        }
    }

    // MARK: full parity

    func testParityWithPythonModel() throws {
        let parity = try Self.parity()
        XCTAssertEqual(parity.cases.count, 12)
        let draws = try BeachModel.loadBundledDraws()
        var maxDiff: [String: Double] = [:]
        let start = Date()
        for c in parity.cases {
            let pin = try Self.pin(c.pin)
            let out = BeachModel.run(pin: pin, trains: c.modelTrains, tideTableFt: c.tide_table_ft, draws: draws)
            let label = "\(c.pin) \(c.date)"
            func cmp(_ name: String, _ got: [Double?], _ want: [Double?], abs absTol: Double, rel: Double = 0) {
                XCTAssertEqual(got.count, want.count, "\(label) \(name) count")
                for (h, (g, w)) in zip(got, want).enumerated() {
                    switch (g, w) {
                    case (nil, nil): continue
                    case let (g?, w?):
                        let d = Swift.abs(g - w)
                        maxDiff[name] = max(maxDiff[name] ?? 0, d)
                        XCTAssertLessThanOrEqual(d, max(absTol, rel * Swift.abs(w)),
                                                 "\(label) \(name) hour \(h): \(g) vs \(w)")
                    default:
                        XCTFail("\(label) \(name) hour \(h): \(String(describing: g)) vs \(String(describing: w))")
                    }
                }
            }
            cmp("kj", out.kj, c.expect.kj, abs: 1e-6, rel: 1e-6)
            cmp("kj_offshore", out.kjOffshore, c.expect.kj_offshore, abs: 1e-6, rel: 1e-6)
            cmp("breaker_m", out.breakerM, c.expect.breaker_m, abs: 1e-6)
            cmp("break_m", out.breakM, c.expect.break_m, abs: 1e-6)
            cmp("break_m_p10", out.breakMP10, c.expect.break_m_p10, abs: 1e-6)
            cmp("break_m_p90", out.breakMP90, c.expect.break_m_p90, abs: 1e-6)
            cmp("iribarren", out.iribarren, c.expect.iribarren, abs: 1e-6)
            XCTAssertEqual(out.breakerType.map { $0?.rawValue }, c.expect.breaker_type, label)
            let ref = try XCTUnwrap(BeachModel.dailyReferenceKJ(pin: pin, trains: c.modelTrains))
            let dRef = Swift.abs(ref - c.expect.kj_ref_daily)
            maxDiff["kj_ref_daily"] = max(maxDiff["kj_ref_daily"] ?? 0, dRef)
            XCTAssertLessThanOrEqual(dRef, max(1e-6, 1e-6 * c.expect.kj_ref_daily), "\(label) kj_ref_daily")
        }
        let elapsed = Date().timeIntervalSince(start)
        print("BeachModel parity: 12 cases x 24 h x 400 draws in \(String(format: "%.2f", elapsed)) s; max |diff|:",
              maxDiff.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
    }

    func testCentralOnlyRunSkipsRangeAndNilTideGivesNil() throws {
        let c = try XCTUnwrap(Self.parity().cases.first { $0.pin == "samara_town" })
        let pin = try Self.pin(c.pin)
        var tide = c.tide_table_ft
        tide[3] = nil
        let out = BeachModel.run(pin: pin, trains: c.modelTrains, tideTableFt: tide, draws: nil)
        XCTAssertTrue(out.breakMP10.allSatisfy { $0 == nil })
        XCTAssertTrue(out.breakMP90.allSatisfy { $0 == nil })
        XCTAssertNil(out.kj[3]); XCTAssertNil(out.breakM[3]); XCTAssertNil(out.breakerType[3])
        XCTAssertNil(out.breakerM[3]); XCTAssertNil(out.iribarren[3])
        XCTAssertNotNil(out.kjOffshore[3])
        XCTAssertEqual(try XCTUnwrap(out.kj[4]), try XCTUnwrap(c.expect.kj[4]), accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(out.breakM[4]), try XCTUnwrap(c.expect.break_m[4]), accuracy: 1e-6)
    }

    // MARK: named checks

    private func namedCheck(pin key: String, date: String, refKJ: Double, type: WaveBreakerType,
                            feet: ClosedRange<Double>) throws {
        let c = try XCTUnwrap(Self.parity().cases.first { $0.pin == key && $0.date == date })
        let pin = try Self.pin(key)
        let ref = try XCTUnwrap(BeachModel.dailyReferenceKJ(pin: pin, trains: c.modelTrains))
        XCTAssertEqual(ref, refKJ, accuracy: refKJ * 0.05, "\(key) \(date) daily reference kJ")
        let out = BeachModel.run(pin: pin, trains: c.modelTrains, tideTableFt: c.tide_table_ft, draws: nil)
        for h in 6...18 {
            XCTAssertEqual(out.breakerType[h], type, "\(key) \(date) hour \(h)")
            let ftDist = try XCTUnwrap(out.breakM[h]) / BeachModel.ft
            XCTAssertTrue(feet.contains(ftDist.rounded()), "\(key) \(date) hour \(h): \(ftDist) ft")
        }
    }

    func testSamaraTownNewYearsEve() throws {
        try namedCheck(pin: "samara_town", date: "2026-12-31", refKJ: 3.27, type: .spilling, feet: 81...127)
    }

    func testCarrilloEastNewYearsDay() throws {
        try namedCheck(pin: "carrillo_east", date: "2027-01-01", refKJ: 5.13, type: .plunging, feet: 55...73)
    }

    // MARK: physics helpers against textbook values

    func testPhysicsHelpers() {
        let P = WavePhysics.self
        XCTAssertEqual(P.energyKJ(h: 1.12, t: 11.8), 171.4, accuracy: 0.1)
        XCTAssertEqual(BeachModel.energyK, 1025 * 9.81 * 9.81 / (32 * Double.pi) / 1000, accuracy: 1e-15)
        XCTAssertEqual(2 * Double.pi / P.wavenumber(t: 10, depth: 5000), 156.13, accuracy: 0.1)
        XCTAssertEqual(P.celerity(t: 12, depth: 1.0), (9.81 * 1.0).squareRoot(), accuracy: 0.03)
        // shoaling coefficient minimum 0.913 near d/L0 = 0.157 (Dean & Dalrymple)
        var best = (ks: Double.infinity, d: 0.0)
        for i in 0..<4000 {
            let d = 5 + 195 * Double(i) / 3999
            let ks = P.shoalCoeff(t: 10, depth: d)
            if ks < best.ks { best = (ks, d) }
        }
        XCTAssertEqual(best.ks, 0.913, accuracy: 0.002)
        XCTAssertEqual(best.d / 156.13, 0.157, accuracy: 0.01)
        XCTAssertEqual(P.komarGaughan(h0p: 1, t: 10), 1.547, accuracy: 0.002)
        XCTAssertEqual(P.weggelGamma(slope: 1e-9, hb: 1, t: 10), 0.78, accuracy: 0.001)
        XCTAssertEqual(P.weggelGamma(slope: 0.1, hb: 0.005 * 9.81 * 100, t: 10), 1.366 - 37.21 * 0.005,
                       accuracy: 0.005)
        let s = P.snellRefraction(alphaDeg: 45, t: 12, depthFrom: 5000, depthTo: 2.0)
        let cRatio = P.celerity(t: 12, depth: 2.0) / P.celerity(t: 12, depth: 5000)
        XCTAssertEqual(s.alphaDeg, asin(sin(Double.pi / 4) * cRatio) * 180 / Double.pi, accuracy: 1e-6)
        XCTAssertEqual(s.kr, (cos(Double.pi / 4) / cos(s.alphaDeg * Double.pi / 180)).squareRoot(), accuracy: 1e-9)
        XCTAssertEqual(P.iribarren(slope: 0.05, hb: 1, t: 10), 0.625, accuracy: 0.001)
        XCTAssertEqual(BeachModel.breakerType(iribarren: 0.3, breakM: 30), .spilling)
        XCTAssertEqual(BeachModel.breakerType(iribarren: 0.625, breakM: 30), .plunging)
        XCTAssertEqual(BeachModel.breakerType(iribarren: 0.625, breakM: 10), .shoreDump)
        XCTAssertEqual(BeachModel.breakerType(iribarren: 2.5, breakM: 30), .surging)
        XCTAssertEqual(BeachModel.breakerType(iribarren: nil, breakM: nil), .flat)
        XCTAssertEqual(WaveBreakerType.allCases.map(\.rawValue),
                       ["spilling", "plunging", "shore_dump", "surging", "flat"])
        // window shares
        XCTAssertEqual(WaveWindow(sectors: [[0, 359]]).shareAndDirection(dirDeg: 200, sigmaDeg: 15).share, 1.0,
                       accuracy: 1e-9)
        XCTAssertEqual(WaveWindow(sectors: [[110, 200]]).shareAndDirection(dirDeg: 200.5, sigmaDeg: 15).share, 0.5,
                       accuracy: 0.02)
        XCTAssertEqual(WaveWindow(sectors: [[150, 230]]).shareAndDirection(dirDeg: 265, sigmaDeg: 15).share, 0.0105,
                       accuracy: 0.004)
        XCTAssertEqual(WaveWindow(sectors: [[150, 230]]).shareAndDirection(dirDeg: nil, sigmaDeg: 15).share, 0)
        // profile with two slopes
        let p = BeachProfile(segments: [.init(zTop: 3.0, zBottom: 1.5, slope: 0.10),
                                        .init(zTop: 1.5, zBottom: -5.0, slope: 0.02)])
        XCTAssertEqual(p.x(ofZ: 1.5), 15.0, accuracy: 1e-9)
        XCTAssertEqual(p.x(ofZ: 0.5), 65.0, accuracy: 1e-9)
        XCTAssertEqual(P.breakPoint(profile: p, tideM: 1.0, hbM: 0.78, tS: 12, gamma: 0.78).distM, 50.0,
                       accuracy: 1e-6)
        XCTAssertEqual(P.breakPoint(profile: p, tideM: 2.8, hbM: 0.78, tS: 12, gamma: 0.78).distM, 10.0,
                       accuracy: 1e-6)
        // numpy linear percentile
        let v = [4.0, 1, 3, 2, .nan, 5]
        XCTAssertEqual(P.nanPercentile(v, 10), 1.4)
        XCTAssertEqual(try XCTUnwrap(P.nanPercentile(v, 90)), 4.6, accuracy: 1e-12)
        XCTAssertNil(P.nanPercentile([.nan], 50))
        XCTAssertEqual(BeachModel.tideScale.mid, 0.78)
        XCTAssertEqual(BeachModel.tideScale.lo, 0.72)
        XCTAssertEqual(BeachModel.tideScale.hi, 0.84)
    }
}
