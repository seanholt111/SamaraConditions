import Foundation

/// The `Example data` badge rule for Build 5 (lead decision at merge 5.01c).
///
/// The per-beach files (`BeachesFile`, docs/DATA-CONTRACT-build5.md) carry no validation block,
/// so real published data is NOT example data. A layer shows the badge only when:
///   1. the snapshot comes from the bundled fixture (UI tests, previews): every layer;
///   2. a feed the layer is drawn from is flagged not solid in the file's `sources`:
///        marine `ok == false` or `grid_changed == true` → energy, break + tide, map, history;
///        weather `ok == false`                          → clouds · rain · UV, WBGT, wind;
///        tides `ok == false`                            → break + tide;
///   3. the day the layer is drawn for has `complete == false`: every layer drawn for that day
///      (and that day's History cell).
public enum UILogicExampleData {
    /// A drawn layer that may show the badge on its own.
    public enum Layer: String, CaseIterable, Sendable {
        case cloudsRainUV, wbgt, energy, breakTide, map, wind, history
    }

    public enum Feed: String, CaseIterable, Sendable {
        case marine, weather, tides
    }

    /// Which feeds of `sources` each layer is drawn from.
    public static func feeds(_ layer: Layer) -> [Feed] {
        switch layer {
        case .energy, .map, .history: return [.marine]
        case .breakTide: return [.marine, .tides]
        case .cloudsRainUV, .wbgt, .wind: return [.weather]
        }
    }

    /// The parts of a file's `sources` block the rule reads.
    public struct SourceFlags: Equatable, Sendable {
        public var marineOK: Bool
        public var marineGridChanged: Bool
        public var weatherOK: Bool
        public var tidesOK: Bool

        public init(marineOK: Bool = true, marineGridChanged: Bool = false, weatherOK: Bool = true, tidesOK: Bool = true) {
            self.marineOK = marineOK
            self.marineGridChanged = marineGridChanged
            self.weatherOK = weatherOK
            self.tidesOK = tidesOK
        }

        public init(_ sources: BeachesFile.Sources) {
            self.init(
                marineOK: sources.marine.ok,
                marineGridChanged: sources.marine.gridChanged,
                weatherOK: sources.weather.ok,
                tidesOK: sources.tides.ok
            )
        }

        public static let allSolid = SourceFlags()

        /// True when the feed is flagged fine: ok, and for marine also on the expected grid cell.
        public func isSolid(_ feed: Feed) -> Bool {
            switch feed {
            case .marine: return marineOK && !marineGridChanged
            case .weather: return weatherOK
            case .tides: return tidesOK
            }
        }
    }

    /// - Parameters:
    ///   - fromFixture: the snapshot was read from the bundled fixture.
    ///   - sources: flags of the file the layer's data came from; nil = no file (nothing drawn).
    ///   - incompleteDay: the day (or any of the days) the layer is drawn for has `complete == false`.
    public static func isExample(_ layer: Layer, fromFixture: Bool, sources: SourceFlags?, incompleteDay: Bool) -> Bool {
        if fromFixture { return true }
        if incompleteDay { return true }
        guard let sources else { return false }
        return feeds(layer).contains { !sources.isSolid($0) }
    }
}
