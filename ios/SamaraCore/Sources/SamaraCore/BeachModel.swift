import Foundation

// MARK: - Inputs (pins.json, draws.json)

public struct WaveModelRange: Codable, Equatable, Sendable {
    public var lo: Double, mid: Double, hi: Double
    public init(lo: Double, mid: Double, hi: Double) { self.lo = lo; self.mid = mid; self.hi = hi }
}

/// One entry of `pins.json` (bundled as beach-pins.json).
public struct WaveModelPin: Codable, Equatable, Sendable, Identifiable {
    public struct Profile: Codable, Equatable, Sendable {
        public var tanbTableFrame: Double
        public var zMinTableM: Double
        public var zMaxTableM: Double
        /// Optional measured two-slope stretch: [z_top, z_bottom, slope] in the table frame.
        public var segmentsTable: [[Double]]?
        public var subFactor: WaveModelRange?

        enum CodingKeys: String, CodingKey {
            case tanbTableFrame = "tanb_table_frame", zMinTableM = "z_min_table_m",
                 zMaxTableM = "z_max_table_m", segmentsTable = "segments_table", subFactor = "sub_factor"
        }
    }

    public struct ReferenceKJ: Codable, Equatable, Sendable {
        public var q1: Double, median: Double, q3: Double, p90: Double
    }

    public var id: String
    public var key: String
    public var name: String
    public var shortName: String
    public var beach: String
    public var lat: Double
    public var lon: Double
    public var shoreNormalDeg: Double
    public var shoreNormalPmDeg: Double
    public var sectorsLand: [[Double]]
    public var sectorsClear: [[Double]]
    public var kLocal: WaveModelRange
    public var reefCrestM: WaveModelRange
    public var profile: Profile
    public var referenceKj: ReferenceKJ

    enum CodingKeys: String, CodingKey {
        case id, key, name, beach, lat, lon, profile
        case shortName = "short_name", shoreNormalDeg = "shore_normal_deg",
             shoreNormalPmDeg = "shore_normal_pm_deg", sectorsLand = "sectors_land",
             sectorsClear = "sectors_clear", kLocal = "k_local", reefCrestM = "reef_crest_m",
             referenceKj = "reference_kj"
    }
}

/// The whole of `pins.json`.
public struct WaveModelPinsFile: Codable, Equatable, Sendable {
    public struct Reference: Codable, Equatable, Sendable {
        public var period: String
        public var rule: String
        public var tideTableM: Double
        enum CodingKeys: String, CodingKey { case period, rule, tideTableM = "tide_table_m" }
    }
    public var version: Int
    public var note: String?
    public var reference: Reference
    public var pins: [WaveModelPin]
}

/// `draws.json`: the 400 uncertainty draws of the review model, in draw order.
public struct WaveModelDraws: Codable, Equatable, Sendable {
    public struct Common: Codable, Equatable, Sendable {
        public var cellDepthM: [Double]
        public var spreadSwellDeg: [Double]
        public var spreadWindseaDeg: [Double]
        public var periodFactor: [Double]
        public var heightFactor: [Double]
        public var gammaFactor: [Double]
        public var tideOffsetM: [Double]
        public var normalOffsetDeg: [Double]
        public var tideScale: [Double]
        public var upperFactor: [Double]
        public var slopeFactor: [Double]
        public var reefGamma: [Double]

        enum CodingKeys: String, CodingKey {
            case cellDepthM = "cell_depth_m", spreadSwellDeg = "spread_swell_deg",
                 spreadWindseaDeg = "spread_windsea_deg", periodFactor = "period_factor",
                 heightFactor = "height_factor", gammaFactor = "gamma_factor",
                 tideOffsetM = "tide_offset_m", normalOffsetDeg = "normal_offset_deg",
                 tideScale = "tide_scale", upperFactor = "upper_factor",
                 slopeFactor = "slope_factor", reefGamma = "reef_gamma"
        }
    }

    public struct Pin: Codable, Equatable, Sendable {
        public var kLocal: [Double]
        public var subFactor: [Double]
        public var reefCrestM: [Double]
        public var normalNoiseDeg: [Double]
        enum CodingKeys: String, CodingKey {
            case kLocal = "k_local", subFactor = "sub_factor", reefCrestM = "reef_crest_m",
                 normalNoiseDeg = "normal_noise_deg"
        }
    }

    public var version: Int
    public var seed: Int
    public var n: Int
    public var note: String?
    public var common: Common
    public var pins: [String: Pin]
}

// MARK: - Wave trains and outputs

/// One wave train (swell, secondary swell or wind sea), hourly; nil = missing.
public struct WaveTrain: Equatable, Sendable {
    public var h: [Double?]
    public var t: [Double?]
    public var dir: [Double?]
    public init(h: [Double?], t: [Double?], dir: [Double?]) { self.h = h; self.t = t; self.dir = dir }
}

public struct WaveModelTrains: Equatable, Sendable {
    public var swell: WaveTrain
    public var swell2: WaveTrain
    public var windsea: WaveTrain
    public init(swell: WaveTrain, swell2: WaveTrain, windsea: WaveTrain) {
        self.swell = swell; self.swell2 = swell2; self.windsea = windsea
    }
    var hours: Int { max(swell.h.count, swell2.h.count, windsea.h.count) }
}

/// Breaker type words; raw values are the strings used in beaches.json.
public enum WaveBreakerType: String, Codable, CaseIterable, Sendable {
    case spilling, plunging
    case shoreDump = "shore_dump"
    case surging, flat
}

/// Hourly model output for one pin; nil = no inputs (tide missing).
public struct WaveModelHourly: Equatable, Sendable {
    public var kj: [Double?]
    public var kjOffshore: [Double?]
    public var breakerM: [Double?]
    public var breakM: [Double?]
    public var breakMP10: [Double?]
    public var breakMP90: [Double?]
    public var iribarren: [Double?]
    public var breakerType: [WaveBreakerType?]
}

// MARK: - Model

/// The per-beach wave-breaking model (port of analysis/wave-review/breaking/model.py
/// with the textbook energy constant and the uncertainty draws read from draws.json).
public enum BeachModel {
    public static let energyK = WavePhysics.energyK
    public static let ft = WavePhysics.ft
    public static let tideScale = WaveModelRange(lo: 0.72, mid: 0.78, hi: 0.84)
    public static let reefGamma = WaveModelRange(lo: 0.40, mid: 0.55, hi: 0.70)
    public static let referenceTideTableM = 1.4
    public static let daylightHours = 6...18
    public static let referenceHours = 6...21
    public static let iribarrenSpillingBelow = 0.4
    public static let iribarrenPlungingTo = 2.0
    public static let shoreDumpWithinFt = 50.0
    public static let rangePercentiles = (10.0, 90.0)
    /// Depth in which the incoming height at the reef edge is evaluated (m).
    public static let reefEdgeDepthM = 4.0

    // central values of the review model's PARAMS
    static let centralCellDepth = 20.0
    static let centralSpreadSwell = 15.0
    static let centralSpreadWind = 30.0
    static let centralPeriodFactor = 1.1
    static let centralUpperFactor = 1.5
    static let defaultSubFactor = 1.0

    // MARK: bundled data

    public static func loadBundledPinsFile() throws -> WaveModelPinsFile {
        try JSONDecoder().decode(WaveModelPinsFile.self, from: bundled("beach-pins"))
    }

    /// Pins in file order P1..P6.
    public static func loadBundledPins() throws -> [WaveModelPin] { try loadBundledPinsFile().pins }

    public static func loadBundledDraws() throws -> WaveModelDraws {
        try JSONDecoder().decode(WaveModelDraws.self, from: bundled("beach-draws"))
    }

    static func bundled(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: name + ".json"])
        }
        return try Data(contentsOf: url)
    }

    // MARK: profile

    /// Beach profile in real metres (model.profile_from): upper beach (first
    /// measured slope x upperFactor, 3 m tall), the measured stretch, and the
    /// extrapolated stretch below the lowest waterline (last slope x subFactor).
    public static func profile(_ p: WaveModelPin.Profile, tideScale ts: Double, slopeFactor: Double = 1.0,
                               upperFactor: Double? = nil, subFactor: Double? = nil) -> BeachProfile {
        let uf = upperFactor ?? centralUpperFactor
        let sf = subFactor ?? p.subFactor?.mid ?? defaultSubFactor
        let meas: [[Double]]
        if let s = p.segmentsTable, !s.isEmpty {
            meas = s
        } else {
            meas = [[p.zMaxTableM, p.zMinTableM, p.tanbTableFrame]]
        }
        let segs = meas.map {
            BeachProfile.Segment(zTop: $0[0] * ts, zBottom: $0[1] * ts, slope: $0[2] * slopeFactor * ts)
        }
        let top = segs[0], bottom = segs[segs.count - 1]
        let all = [BeachProfile.Segment(zTop: top.zTop + 3.0, zBottom: top.zTop, slope: top.slope * uf)]
            + segs + [BeachProfile.Segment(zTop: bottom.zBottom, zBottom: -50.0, slope: bottom.slope * sf)]
        return BeachProfile(segments: all, measuredFloor: bottom.zBottom, measuredTop: top.zTop)
    }

    // MARK: one deterministic pass

    struct Params {
        var cellDepth: Double
        var spreadSwell: Double
        var spreadWind: Double
        var periodFactor: Double
        var heightFactor: Double
        var gammaFactor: Double
        var tideOffset: Double
        var normalOffset: Double
        var kLocal: Double
        var reefCrest: Double
        var reefGamma: Double
        var tideScale: Double
        var profile: BeachProfile
    }

    static func centralParams(_ pin: WaveModelPin) -> Params {
        Params(cellDepth: centralCellDepth, spreadSwell: centralSpreadSwell, spreadWind: centralSpreadWind,
               periodFactor: centralPeriodFactor, heightFactor: 1.0, gammaFactor: 1.0, tideOffset: 0.0,
               normalOffset: 0.0, kLocal: pin.kLocal.mid, reefCrest: pin.reefCrestM.mid,
               reefGamma: reefGamma.mid, tideScale: tideScale.mid,
               profile: profile(pin.profile, tideScale: tideScale.mid))
    }

    static func drawParams(_ pin: WaveModelPin, _ c: WaveModelDraws.Common, _ p: WaveModelDraws.Pin,
                           _ i: Int) -> Params {
        Params(cellDepth: c.cellDepthM[i], spreadSwell: c.spreadSwellDeg[i], spreadWind: c.spreadWindseaDeg[i],
               periodFactor: c.periodFactor[i], heightFactor: c.heightFactor[i], gammaFactor: c.gammaFactor[i],
               tideOffset: c.tideOffsetM[i], normalOffset: c.normalOffsetDeg[i] + p.normalNoiseDeg[i],
               kLocal: p.kLocal[i], reefCrest: p.reefCrestM[i], reefGamma: c.reefGamma[i],
               tideScale: c.tideScale[i],
               profile: profile(pin.profile, tideScale: c.tideScale[i], slopeFactor: c.slopeFactor[i],
                                upperFactor: c.upperFactor[i], subFactor: p.subFactor[i]))
    }

    struct HourResult {
        var hb: Double        // 0 when no breaking wave
        var dist: Double?     // nil when flat
        var xi: Double?
        var kjBeach: Double
        var kjCell: Double
    }

    struct Windows {
        let land: WaveWindow
        let clear: WaveWindow
    }

    static func windows(_ pin: WaveModelPin) -> Windows {
        Windows(land: WaveWindow(sectors: pin.sectorsLand), clear: WaveWindow(sectors: pin.sectorsClear))
    }

    static func value(_ a: [Double?], _ i: Int) -> Double? { i < a.count ? a[i] : nil }

    /// One pass for all hours (model.one_run). tideTableM: tide-table metres; nil -> nil result.
    static func oneRun(_ pin: WaveModelPin, _ win: Windows, _ trains: WaveModelTrains,
                       tideTableM: [Double?], _ p: Params) -> [HourResult?] {
        let g = WavePhysics.self
        let normal = pin.shoreNormalDeg + p.normalOffset
        let tabs = [
            (win.land.table(sigmaDeg: p.spreadSwell), win.clear.table(sigmaDeg: p.spreadSwell)),
            (win.land.table(sigmaDeg: p.spreadWind), win.clear.table(sigmaDeg: p.spreadWind)),
        ]
        let list: [(WaveTrain, Int)] = [(trains.swell, 0), (trains.swell2, 0), (trains.windsea, 1)]
        var out = [HourResult?](repeating: nil, count: tideTableM.count)
        for hour in 0..<tideTableM.count {
            guard let tt = tideTableM[hour], tt.isFinite else { continue }
            let tideReal = tt * p.tideScale
            let dReef = max(tideReal + p.tideOffset - p.reefCrest, 0.0)
            var eB = 0.0, eBT = 0.0, kjCell = 0.0, kjPin = 0.0
            for (train, kind) in list {
                let h = value(train.h, hour), t = value(train.t, hour), d = value(train.dir, hour)
                let ok: Bool
                if let h, let t, let d, h.isFinite, t.isFinite, d.isFinite, h > 0.01, t > 1.0 { ok = true } else { ok = false }
                let hh = ok ? h! : 0.0
                let tt = ok ? t! : 8.0
                var shareLand = 0.0, shareClear = 0.0, alpha = 0.0
                if ok {
                    let (sl, dmean) = WaveWindow.lookup(tabs[kind].0, d)
                    let (sc, _) = WaveWindow.lookup(tabs[kind].1, d)
                    shareLand = sl
                    shareClear = min(sc, sl)
                    if let dmean { alpha = g.angdiff(dmean, normal) }
                }
                if !(abs(alpha) < 90.0) { shareLand = 0; shareClear = 0 }
                let tb = tt * p.periodFactor
                let h0 = hh / g.shoalCoeff(t: tb, depth: p.cellDepth)
                let hEdge = max(h0 * g.shoalCoeff(t: tb, depth: reefEdgeDepthM), 1e-3)
                let ratio = p.reefGamma * dReef / hEdge
                let tau = min(1.0, ratio * ratio)
                let share = shareClear + (shareLand - shareClear) * tau
                var depthB = 1.0
                var hb = 0.0
                let c1 = g.celerity(t: tb, depth: p.cellDepth)
                let rootShare = share.squareRoot()
                for _ in 0..<3 {
                    let kr = g.snell(alphaDeg: alpha, c1: c1, c2: g.celerity(t: tb, depth: max(depthB, 0.2))).kr
                    let h0p = h0 * rootShare * kr * p.kLocal
                    hb = g.komarGaughan(h0p: h0p, t: tb) * p.heightFactor
                    depthB = max(hb / 0.78, 0.2)
                }
                eB += hb * hb
                eBT += hb * hb * tb
                let e = g.energyKJ(h: hh, t: tt)
                kjCell += e
                kjPin += e * share
            }
            let hbS = eB.squareRoot()
            let tB: Double? = eB > 0 ? eBT / max(eB, 1e-12) : nil
            let live = hbS > 0.05
            let hbUse = live ? hbS : 0.05
            let tUse = tB ?? 8.0
            let tide = tideReal + p.tideOffset
            let bp0 = g.breakPoint(profile: p.profile, tideM: tide, hbM: hbUse, tS: tUse)
            let gam = g.clip(bp0.gamma * p.gammaFactor, 0.5, 1.4)
            let bp = g.breakPoint(profile: p.profile, tideM: tide, hbM: hbUse, tS: tUse, gamma: gam)
            out[hour] = HourResult(hb: live ? hbUse : 0.0, dist: live ? bp.distM : nil, xi: live ? bp.xiB : nil,
                                   kjBeach: kjPin * (p.kLocal * p.kLocal), kjCell: kjCell)
        }
        return out
    }

    /// Sum of the three trains' textbook kJ at the model cell, before direction,
    /// reef and local factor (missing or negligible trains count 0).
    public static func offshoreKJ(_ trains: WaveModelTrains, hour: Int) -> Double {
        var sum = 0.0
        for train in [trains.swell, trains.swell2, trains.windsea] {
            if let h = value(train.h, hour), let t = value(train.t, hour), let d = value(train.dir, hour),
               h.isFinite, t.isFinite, d.isFinite, h > 0.01, t > 1.0 {
                sum += WavePhysics.energyKJ(h: h, t: t)
            }
        }
        return sum
    }

    /// Breaker type from the central run (flat = no breaking wave reaches the pin).
    public static func breakerType(iribarren xi: Double?, breakM: Double?) -> WaveBreakerType {
        guard let xi, xi.isFinite else { return .flat }
        if xi < iribarrenSpillingBelow { return .spilling }
        if xi <= iribarrenPlungingTo {
            if let d = breakM, d < shoreDumpWithinFt * ft { return .shoreDump }
            return .plunging
        }
        return .surging
    }

    // MARK: public API

    /// Central run for every hour plus, if draws are given, the 10th-90th
    /// percentile of the break distance over the draws. tideTableFt: Puntarenas
    /// table height (ft MLLW) per hour; a nil tide gives nil outputs for that
    /// hour (kjOffshore, which does not depend on the tide, is still given).
    public static func run(pin: WaveModelPin, trains: WaveModelTrains, tideTableFt: [Double?],
                           draws: WaveModelDraws?) -> WaveModelHourly {
        let win = windows(pin)
        let tideM = tideTableFt.map { $0.map { $0 * ft } }
        let n = tideM.count
        let cen = oneRun(pin, win, trains, tideTableM: tideM, centralParams(pin))
        // kJ at the model cell never depends on the tide
        let offshore: [Double?] = (0..<n).map { offshoreKJ(trains, hour: $0) }
        var p10 = [Double?](repeating: nil, count: n)
        var p90 = [Double?](repeating: nil, count: n)
        if let draws, let pd = draws.pins[pin.key] {
            let count = min(draws.n, draws.common.cellDepthM.count, pd.kLocal.count)
            var stack = [[Double]](repeating: [Double](repeating: .nan, count: count), count: n)
            for i in 0..<count {
                let r = oneRun(pin, win, trains, tideTableM: tideM, drawParams(pin, draws.common, pd, i))
                for h in 0..<n { if let d = r[h]?.dist { stack[h][i] = d } }
            }
            for h in 0..<n where cen[h] != nil {
                p10[h] = WavePhysics.nanPercentile(stack[h], rangePercentiles.0)
                p90[h] = WavePhysics.nanPercentile(stack[h], rangePercentiles.1)
            }
        }
        return WaveModelHourly(
            kj: cen.map { $0?.kjBeach },
            kjOffshore: offshore,
            breakerM: cen.map { $0?.hb },
            breakM: cen.map { $0?.dist },
            breakMP10: p10,
            breakMP90: p90,
            iribarren: cen.map { $0?.xi },
            breakerType: cen.map { r in r.map { breakerType(iribarren: $0.xi, breakM: $0.dist) } })
    }

    /// Hourly beach kJ with the tide held at the reference mid-tide (1.4 m on the table).
    public static func referenceKJ(pin: WaveModelPin, trains: WaveModelTrains) -> [Double] {
        let tide = [Double?](repeating: referenceTideTableM, count: trains.hours)
        return oneRun(pin, windows(pin), trains, tideTableM: tide, centralParams(pin)).map { $0?.kjBeach ?? 0 }
    }

    /// Median of the reference-tide kJ over hours 06..21 (indices into a 24-hour day).
    public static func dailyReferenceKJ(pin: WaveModelPin, trains: WaveModelTrains,
                                        hours: ClosedRange<Int> = referenceHours) -> Double? {
        let kj = referenceKJ(pin: pin, trains: trains)
        let vals = hours.filter { $0 < kj.count }.map { kj[$0] }
        return median(vals)
    }

    static func median(_ v: [Double]) -> Double? {
        let s = v.filter { $0.isFinite }.sorted()
        guard !s.isEmpty else { return nil }
        let m = s.count / 2
        return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2
    }
}
