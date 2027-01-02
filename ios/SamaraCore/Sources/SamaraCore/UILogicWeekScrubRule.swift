import Foundation

/// Which events set, keep or clear the shared Week scrub (spec section 4), as a pure value type.
///
/// The rule: a row drag sets the scrub, lifting the finger keeps it, and a tab switch, a tap on
/// empty Week space or opening a Day clears it. Every clear starts a new generation. A row touch
/// captures the generation when it goes down (`token`), and its scrub events are accepted only
/// while that generation is current, so a gesture event that arrives after a tab switch (a late
/// `onChanged` / `onEnded` from the row that just left the screen) can never bring the scrub back.
public enum UILogicWeekScrubRule {
    public enum Event: Equatable {
        /// A scrub x from a row touch (`onChanged` or `onEnded`), carrying the touch's token.
        case touchScrub(token: Int)
        /// VoiceOver adjustable step on a row: always a fresh, deliberate scrub.
        case adjust
        /// The finger lifted (or the touch was cancelled, or its row left the screen).
        case release
        case tabChanged
        case emptyTap
        case openDay
    }

    public enum Effect: Equatable {
        /// Write the new scrub.
        case set
        /// Leave the scrub as it is.
        case keep
        /// Remove the scrub.
        case clear
        /// Drop the event: it belongs to a touch from before the last clear.
        case ignore
    }

    public struct Gate: Equatable {
        public private(set) var generation: Int = 0

        public init() {}

        /// Captured by a row when a touch goes down.
        public var token: Int { generation }

        public mutating func apply(_ event: Event) -> Effect {
            switch event {
            case .touchScrub(let token):
                return token == generation ? .set : .ignore
            case .adjust:
                return .set
            case .release:
                return .keep
            case .tabChanged, .emptyTap, .openDay:
                generation &+= 1
                return .clear
            }
        }
    }
}
