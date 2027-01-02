import Foundation

/// Wave-breaking physics for the per-beach model: a scalar port of
/// `analysis/wave-review/breaking/wavephys.py`. Units are SI (metres, seconds,
/// degrees). Each formula is a standard published one; the source is named
/// next to it. The operation order follows the numpy reference so the Swift
/// numbers match the Python pipeline to rounding error.
public enum WavePhysics {
    public static let g = 9.81
    public static let rho = 1025.0
    public static let ft = 0.3048
    /// Textbook energy constant, kJ per m^2 s^2: rho g^2 / (32 pi) / 1000.
    public static let energyK = rho * g * g / (32 * Double.pi) / 1000.0

    /// Wave energy per metre of crest per wave (kJ): rho g^2 H^2 T^2 / (32 pi) / 1000.
    public static func energyKJ(h: Double, t: Double) -> Double {
        energyK * (h * h) * (t * t)
    }

    /// Linear dispersion w^2 = g k tanh(k d), Newton iteration from Eckart's start.
    public static func wavenumber(t: Double, depth d: Double) -> Double {
        let w = 2 * Double.pi / t
        let w2 = w * w
        var k = w2 / g / (tanh(w2 * d / g)).squareRoot()
        for _ in 0..<8 {
            let th = tanh(k * d)
            let f = g * k * th - w2
            let df = g * th + g * k * d * (1 - th * th)
            k = k - f / df
        }
        return k
    }

    public static func celerity(t: Double, depth: Double) -> Double {
        2 * Double.pi / t / wavenumber(t: t, depth: depth)
    }

    public static func groupSpeed(t: Double, depth: Double) -> Double {
        let k = wavenumber(t: t, depth: depth)
        let kd = k * depth
        let n = 0.5 * (1 + 2 * kd / sinh(2 * kd))
        return n * (2 * Double.pi / t / k)
    }

    /// Linear shoaling coefficient Ks = H(depth)/H(deep) = sqrt(Cg0 / Cg).
    public static func shoalCoeff(t: Double, depth: Double) -> Double {
        let cg0 = g * t / (4 * Double.pi)
        return (cg0 / groupSpeed(t: t, depth: depth)).squareRoot()
    }

    public static func deepWavelength(t: Double) -> Double {
        g * (t * t) / (2 * Double.pi)
    }

    /// Breaker height, Komar & Gaughan (1972): Hb = 0.39 g^(1/5) (T H0'^2)^(2/5).
    public static func komarGaughan(h0p: Double, t: Double) -> Double {
        0.39 * pow(g, 0.2) * pow(t * h0p * h0p, 0.4)
    }

    /// Slope-dependent breaker index Hb/db, Weggel (1972): gamma = b - a Hb/(g T^2),
    /// a = 43.75 (1 - e^(-19 m)), b = 1.56 / (1 + e^(-19.5 m)); clamped to 0.6-1.3.
    public static func weggelGamma(slope m: Double, hb: Double, t: Double) -> Double {
        let a = 43.75 * (1 - exp(-19 * m))
        let b = 1.56 / (1 + exp(-19.5 * m))
        let gam = b - a * hb / (g * (t * t))
        return clip(gam, 0.6, 1.3)
    }

    /// Snell refraction over straight parallel contours. alpha = angle between
    /// the wave direction and the shore normal at depthFrom. Returns the angle
    /// at depthTo (deg) and Kr = sqrt(cos a_from / cos a_to).
    public static func snellRefraction(alphaDeg: Double, t: Double, depthFrom: Double,
                                       depthTo: Double) -> (alphaDeg: Double, kr: Double) {
        let c1 = celerity(t: t, depth: depthFrom)
        return snell(alphaDeg: alphaDeg, c1: c1, c2: celerity(t: t, depth: depthTo))
    }

    static func snell(alphaDeg: Double, c1: Double, c2: Double) -> (alphaDeg: Double, kr: Double) {
        let a = radians(clip(abs(alphaDeg), 0, 85.0))
        let s2 = clip(sin(a) * c2 / c1, -1, 1)
        let a2 = asin(s2)
        return (degrees(a2), (cos(a) / cos(a2)).squareRoot())
    }

    /// Surf-similarity number at the break point: xi_b = tan(beta) / sqrt(Hb / L0).
    public static func iribarren(slope: Double, hb: Double, t: Double) -> Double {
        slope / (hb / deepWavelength(t: t)).squareRoot()
    }

    /// Signed smallest difference a - b in degrees, in [-180, 180).
    public static func angdiff(_ a: Double, _ b: Double) -> Double {
        pymod(a - b + 180.0, 360.0) - 180.0
    }

    /// Python / numpy float modulo (result takes the sign of the divisor).
    public static func pymod(_ a: Double, _ b: Double) -> Double {
        var m = fmod(a, b)
        if m != 0 {
            if (b < 0) != (m < 0) { m += b }
        } else {
            m = b < 0 ? -0.0 : 0.0
        }
        return m
    }

    @inline(__always) static func clip(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
        // numpy.clip: min(max(x, lo), hi), NaN propagates
        if x.isNaN { return x }
        return Swift.min(Swift.max(x, lo), hi)
    }

    @inline(__always) static func radians(_ d: Double) -> Double { d * (Double.pi / 180.0) }
    @inline(__always) static func degrees(_ r: Double) -> Double { r * (180.0 / Double.pi) }
}

// MARK: - Direction window

/// Open-ocean bearings seen from a pin as a 360-entry 0/1 mask (index = the
/// whole-degree compass bearing a swell comes FROM), with the Gaussian
/// directional-spread share tables (wavephys.Window).
public struct WaveWindow: Sendable, Hashable {
    public let mask: [Double]
    let openBearings: [Int]

    public init(sectors: [[Double]]) {
        var m = [Double](repeating: 0, count: 360)
        for s in sectors where s.count >= 2 {
            let lo = Int(s[0].rounded(.toNearestOrEven))
            let hi = Int(s[1].rounded(.toNearestOrEven))
            var b = lo
            let hiMod = ((hi % 360) + 360) % 360
            while true {
                let bm = ((b % 360) + 360) % 360
                m[bm] = 1.0
                if bm == hiMod { break }
                b += 1
            }
        }
        mask = m
        openBearings = (0..<360).filter { m[$0] != 0 }
    }

    /// Share table: for every whole-degree bearing, the fraction of a train's
    /// energy (normal spread, std dev sigma) that lies in the window, and the
    /// mean direction of the admitted part (nil if none).
    public struct Table: Sendable {
        public let share: [Double]
        public let mean: [Double?]
    }

    /// The table for this spread, cached per (window, sigma rounded to 0.5 deg).
    public func table(sigmaDeg: Double) -> Table {
        let key = (sigmaDeg * 2).rounded(.toNearestOrEven) / 2
        return WindowTableCache.shared.table(self, key: key)
    }

    func computeTable(sigma key: Double) -> Table {
        // The kernel only depends on the bearing difference: one circular
        // 360-entry kernel, convolved with the mask.
        var kernel = [Double](repeating: 0, count: 360)
        var total = 0.0
        for d in 0..<360 {
            let diff = Double(d < 180 ? d : d - 360) / key
            kernel[d] = exp(-0.5 * (diff * diff))
            total += kernel[d]
        }
        var sinJ = [Double](repeating: 0, count: 360)
        var cosJ = [Double](repeating: 0, count: 360)
        for j in openBearings {
            let r = WavePhysics.radians(Double(j))
            sinJ[j] = sin(r)
            cosJ[j] = cos(r)
        }
        var share = [Double](repeating: 0, count: 360)
        var mean = [Double?](repeating: nil, count: 360)
        for b in 0..<360 {
            var s = 0.0, sx = 0.0, cx = 0.0
            for j in openBearings {
                let w = kernel[(j - b + 360) % 360] / total
                s += w
                sx += w * sinJ[j]
                cx += w * cosJ[j]
            }
            share[b] = s
            if s > 0 {
                mean[b] = WavePhysics.pymod(WavePhysics.degrees(atan2(sx, cx)) + 360.0, 360.0)
            }
        }
        return Table(share: share, mean: mean)
    }

    /// Share and admitted mean direction for one direction (linear
    /// interpolation between whole degrees). nil direction -> share 0.
    public func shareAndDirection(dirDeg: Double?, sigmaDeg: Double) -> (share: Double, mean: Double?) {
        Self.lookup(table(sigmaDeg: sigmaDeg), dirDeg)
    }

    static func lookup(_ t: Table, _ dirDeg: Double?) -> (share: Double, mean: Double?) {
        guard let d = dirDeg, d.isFinite else { return (0, nil) }
        let dd = WavePhysics.pymod(d, 360.0)
        let fl = floor(dd)
        let i0 = Int(fl) % 360
        let i1 = (i0 + 1) % 360
        let f = dd - fl
        let share = t.share[i0] * (1 - f) + t.share[i1] * f
        guard share > 0 else { return (share, nil) }
        let mean: Double?
        switch (t.mean[i0], t.mean[i1]) {
        case let (m0?, m1?): mean = WavePhysics.pymod(m0 + WavePhysics.angdiff(m1, m0) * f, 360.0)
        case let (m0?, nil): mean = m0
        case let (nil, m1): mean = m1
        }
        return (share, mean)
    }
}

final class WindowTableCache: @unchecked Sendable {
    static let shared = WindowTableCache()
    private struct Key: Hashable { let mask: [Double]; let sigma: Double }
    private var tables: [Key: WaveWindow.Table] = [:]
    private let lock = NSLock()

    func table(_ w: WaveWindow, key: Double) -> WaveWindow.Table {
        let k = Key(mask: w.mask, sigma: key)
        lock.lock()
        if let t = tables[k] { lock.unlock(); return t }
        lock.unlock()
        let t = w.computeTable(sigma: key)
        lock.lock()
        tables[k] = t
        lock.unlock()
        return t
    }
}

// MARK: - Beach profile

/// Cross-shore beach profile: distance seaward X(z) as a piecewise-linear
/// function of elevation z (m above the tide table's zero), from slope
/// segments (z_top, z_bottom, slope) ordered high to low. The last slope
/// continues downward without limit; above the top the first slope continues.
public struct BeachProfile: Sendable, Equatable {
    public struct Segment: Sendable, Equatable {
        public var zTop: Double, zBottom: Double, slope: Double
        public init(zTop: Double, zBottom: Double, slope: Double) {
            self.zTop = zTop; self.zBottom = zBottom; self.slope = slope
        }
    }

    public let segments: [Segment]
    public var measuredFloor: Double?
    public var measuredTop: Double?

    public init(segments: [Segment], measuredFloor: Double? = nil, measuredTop: Double? = nil) {
        precondition(!segments.isEmpty)
        self.segments = segments
        self.measuredFloor = measuredFloor
        self.measuredTop = measuredTop
    }

    public func x(ofZ z: Double) -> Double {
        var x = 0.0
        for s in segments.dropLast() {
            x = x + (WavePhysics.clip(z, s.zBottom, s.zTop) - s.zTop) / -s.slope
        }
        let last = segments[segments.count - 1]
        x = x + (Swift.min(z, last.zTop) - last.zTop) / -last.slope
        let first = segments[0]
        x = x + (z > first.zTop ? (z - first.zTop) / -first.slope : 0.0)
        return x
    }
}

/// Result of `breakPoint`.
public struct BreakPoint: Sendable, Equatable {
    public var depthM: Double
    public var distM: Double
    public var gamma: Double
    public var surfSlope: Double
    public var xiB: Double
}

extension WavePhysics {
    /// Where a wave of breaker height hb breaks on `profile` at water level
    /// tide. gamma nil -> Weggel's index on the mean surf-zone slope
    /// (waterline to break point), iterated.
    public static func breakPoint(profile: BeachProfile, tideM: Double, hbM: Double, tS: Double,
                                  gamma fixed: Double? = nil, iters: Int = 4) -> BreakPoint {
        var gam = fixed ?? 0.78
        let xw = profile.x(ofZ: tideM)
        var db = Double.nan, dist = Double.nan, slope = Double.nan
        for _ in 0..<iters {
            db = hbM / gam
            let xb = profile.x(ofZ: tideM - db)
            dist = Swift.max(xb - xw, 1e-6)
            slope = db / dist
            if fixed == nil { gam = weggelGamma(slope: slope, hb: hbM, t: tS) }
        }
        let xi = iribarren(slope: slope, hb: Swift.max(hbM, 1e-6), t: tS)
        return BreakPoint(depthM: db, distM: dist, gamma: gam, surfSlope: slope, xiB: xi)
    }

    /// numpy.nanpercentile with the default linear method; nil if no finite value.
    public static func nanPercentile(_ values: [Double], _ q: Double) -> Double? {
        let a = values.filter { $0.isFinite }.sorted()
        guard !a.isEmpty else { return nil }
        let n = Double(a.count)
        let qq = q / 100.0
        // numpy _compute_virtual_index with alpha = beta = 1
        let virtual = n * qq + (1 + qq * (1 - 1 - 1)) - 1
        let lo = floor(virtual)
        let t = virtual - lo
        let i0 = Swift.min(Swift.max(Int(lo), 0), a.count - 1)
        let i1 = Swift.min(i0 + 1, a.count - 1)
        let x0 = a[i0], x1 = a[i1]
        let diff = x1 - x0
        return t >= 0.5 ? x1 - diff * (1 - t) : x0 + diff * t
    }
}
