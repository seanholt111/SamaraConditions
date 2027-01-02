import Foundation

/// IMN official notices for Build 5. The per-beach files do not carry alerts
/// (docs/DATA-CONTRACT-build5.md, "Not in the file"); they stay in the old `docs/conditions.json`
/// (`ConditionsFile`, schema_version 1), which the app fetches best-effort next to the new files.
///
/// Only `alerts[]` and `feeds.imn.ok` are read, with a lenient decoder, so a change elsewhere in
/// conditions.json never costs the alerts. Anything unreadable gives nil, never a crash.
public enum UILogicOfficialNotices {
    /// GitHub Pages root is docs/, so docs/conditions.json is published here (same URL the
    /// pre-Build-5 app read).
    public static let publishedURL = URL(string: "https://seanholt111.github.io/SamaraConditions/conditions.json")!

    public struct Notices: Equatable, Sendable {
        public var alerts: [OfficialAlert]
        public var imnOK: Bool

        public init(alerts: [OfficialAlert], imnOK: Bool) {
            self.alerts = alerts
            self.imnOK = imnOK
        }

        /// No conditions.json fetched or cached: no alerts, IMN feed shown as unavailable.
        public static let unavailable = Notices(alerts: [], imnOK: false)
    }

    private struct Minimal: Decodable {
        var alerts: [OfficialAlert]?
        var feeds: MinimalFeeds?
    }

    private struct MinimalFeeds: Decodable {
        var imn: MinimalStamp?
    }

    private struct MinimalStamp: Decodable {
        var ok: Bool?
    }

    /// Alerts and the IMN feed flag from conditions.json data; nil when the data is not a JSON
    /// object of that shape. A missing `feeds.imn.ok` counts as not ok.
    public static func decode(_ data: Data) -> Notices? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let file = try? decoder.decode(Minimal.self, from: data) else { return nil }
        return Notices(alerts: file.alerts ?? [], imnOK: file.feeds?.imn?.ok ?? false)
    }
}
