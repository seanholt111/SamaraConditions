import Foundation

/// Build 5 Week screen gesture logic (Job B, spec section 4). Pure value types so every branch
/// of the tap / scrub / scroll disambiguation is unit-tested. UI-only; no model or contract code.
public enum UILogicWeekGesture {
    // MARK: Thresholds (spec section 4, "Strict State Machine")

    /// A tap moves less than this in total (pt).
    public static let tapMaxTranslation: Double = 10
    /// A tap lasts less than this (seconds).
    public static let tapMaxDuration: TimeInterval = 0.25
    /// Minimum travel along the dominant axis before a drag locks (pt).
    public static let lockDistance: Double = 10
    /// The dominant axis must beat the other by this factor.
    public static let axisRatio: Double = 1.2

    public enum Phase: Equatable {
        /// No touch.
        case idle
        /// Finger down, not yet a scrub or a scroll.
        case pending
        /// Locked into the Week scrub for the rest of the touch.
        case scrubbing
        /// Handed to the ScrollView for the rest of the touch; never scrubs.
        case yielded
    }

    public enum Action: Equatable {
        case none
        /// Move the shared hairline to this x (row coordinates).
        case scrub(x: Double)
        /// Open the row's Day view; x is where the finger went down.
        case tap(x: Double)
        /// Vertical drag: let the ScrollView have it.
        case yieldToScroll
    }

    /// One touch, from touch-down to touch-up.
    public struct State: Equatable {
        public private(set) var phase: Phase = .idle
        public private(set) var startX: Double = 0
        public private(set) var startY: Double = 0
        public private(set) var startTime: TimeInterval = 0

        public init() {}

        /// True while this state is tracking the touch that went down at (startX, startY).
        /// SwiftUI does not always deliver `onEnded` (e.g. a cancelled touch), so a new start
        /// location means a new touch.
        public func isTracking(startX: Double, startY: Double) -> Bool {
            phase != .idle && abs(self.startX - startX) < 0.5 && abs(self.startY - startY) < 0.5
        }

        public mutating func began(x: Double, y: Double, t: TimeInterval) -> Action {
            phase = .pending
            startX = x
            startY = y
            startTime = t
            return .none
        }

        public mutating func moved(x: Double, y: Double, t: TimeInterval) -> Action {
            switch phase {
            case .idle:
                return began(x: x, y: y, t: t)
            case .scrubbing:
                return .scrub(x: x)
            case .yielded:
                return .none
            case .pending:
                let dx = abs(x - startX)
                let dy = abs(y - startY)
                if UILogicWeekGesture.locksHorizontal(dx: dx, dy: dy) {
                    phase = .scrubbing
                    return .scrub(x: x)
                }
                if UILogicWeekGesture.locksVertical(dx: dx, dy: dy) {
                    phase = .yielded
                    return .yieldToScroll
                }
                return .none
            }
        }

        public mutating func ended(x: Double, y: Double, t: TimeInterval) -> Action {
            let current = self
            self = State()
            switch current.phase {
            case .idle, .yielded:
                return .none
            case .scrubbing:
                return .scrub(x: x)
            case .pending:
                let dx = x - current.startX
                let dy = y - current.startY
                let travel = (dx * dx + dy * dy).squareRoot()
                if travel < UILogicWeekGesture.tapMaxTranslation {
                    let duration = t - current.startTime
                    return duration < UILogicWeekGesture.tapMaxDuration ? .tap(x: current.startX) : .none
                }
                // A fast flick may end before any `moved` locked it.
                if UILogicWeekGesture.locksHorizontal(dx: abs(dx), dy: abs(dy)) { return .scrub(x: x) }
                return .none
            }
        }

        public mutating func cancel() {
            self = State()
        }
    }

    static func locksHorizontal(dx: Double, dy: Double) -> Bool {
        dx >= lockDistance && dx > axisRatio * dy
    }

    /// Vertical needs the same travel as horizontal, so finger jitter on a tap never yields.
    static func locksVertical(dx: Double, dy: Double) -> Bool {
        dy >= lockDistance && dy > axisRatio * dx
    }

    // MARK: Hours ↔ x (hours counted from local midnight, plot spans 0…24 h)

    /// Clock hour 0…23 under x; clamped at the plot edges.
    public static func clockHour(atX x: Double, plotLeft: Double, plotRight: Double) -> Int {
        let width = plotRight - plotLeft
        guard width > 0 else { return 0 }
        let fraction = (x - plotLeft) / width
        let hour = Int((fraction * 24).rounded(.down))
        return min(max(hour, 0), 23)
    }

    /// 16 → 15 on a 3-hour step; 16 → 16 on a 1-hour step.
    public static func snap(hour: Int, step: Int) -> Int {
        let size = max(step, 1)
        let clamped = min(max(hour, 0), 23)
        return (clamped / size) * size
    }

    /// Snapped scrub hour under x.
    public static func scrubHour(atX x: Double, plotLeft: Double, plotRight: Double, step: Int) -> Int {
        snap(hour: clockHour(atX: x, plotLeft: plotLeft, plotRight: plotRight), step: step)
    }

    /// Hairline x: the center of the snapped block (3-hour bar center on Waves, hour column center
    /// on Heat and Rain · UV).
    public static func hairlineX(hour: Int, step: Int, plotLeft: Double, plotRight: Double) -> Double {
        let size = Double(max(step, 1))
        let start = Double(snap(hour: hour, step: step))
        let center = min(start + size / 2, 24)
        return plotLeft + (plotRight - plotLeft) * center / 24
    }

    /// Hour a tap opens the Day view at: the clock hour under the finger on the plot, or nil on
    /// the left day-label column (Day then shows now / its default hour).
    public static func tapHour(atX x: Double, labelColumnWidth: Double, plotLeft: Double, plotRight: Double) -> Int? {
        if x < labelColumnWidth { return nil }
        return clockHour(atX: x, plotLeft: plotLeft, plotRight: plotRight)
    }

    /// VoiceOver adjustable action: one step along the shared scrub. With no scrub yet it
    /// starts at noon (snapped).
    public static func stepped(_ hour: Int?, step: Int, up: Bool) -> Int {
        let size = max(step, 1)
        guard let hour else { return snap(hour: 12, step: size) }
        let current = snap(hour: hour, step: size)
        let last = snap(hour: 23, step: size)
        return up ? min(current + size, last) : max(current - size, 0)
    }
}
