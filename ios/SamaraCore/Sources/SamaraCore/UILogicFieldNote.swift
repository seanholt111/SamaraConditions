import Foundation

/// Build 5 field notes (Job B, loop 5.01b): the pure parts, so they compile and are tested on
/// Linux. The payload with exactly the spec section 8 keys, its JSON encoding, the text rules,
/// the drop-box request shape and answer classification, the retry backoff and the one-line
/// status strings. No UI, no storage, no network here.
///
/// Drop-box protocol: mirrors the Build 7 field-note drop-box protocol of the sibling app
/// (one `POST <base>/v1/notes/<lowercase uuid>` per attempt, identity carried by a random
/// per-install number in a header, a whole-body SHA-256 header, no key to send, never follow
/// redirects, same status classification and backoff). The body here is the spec's JSON
/// snapshot instead of that app's binary envelope.
public enum UILogicFieldNote {
    // MARK: Payload

    /// The 16 posted keys, in spec order (spec section 8, "Attached Snapshot Context").
    public static let payloadKeys: [String] = [
        "app_version", "device_id", "created_at_utc", "target_date_cr", "target_hour_cr",
        "pin_id", "pin_name", "modeled_kj", "modeled_break_ft_p50", "modeled_breaker_type",
        "tide_ft", "wind_kmh", "wind_gust_kmh", "wind_from_deg", "wbgt_sun_c", "note_text",
    ]

    /// Exactly what is posted. Missing model values encode as JSON `null`, never a made-up number.
    public struct Payload: Codable, Equatable {
        public var appVersion: String
        public var deviceID: String
        /// ISO-8601 UTC with whole seconds, e.g. "2027-01-02T16:15:00Z".
        public var createdAtUTC: String
        /// "2027-01-01" (Costa Rica calendar day).
        public var targetDateCR: String
        public var targetHourCR: Int
        public var pinID: Int
        public var pinName: String
        public var modeledKj: Double?
        public var modeledBreakFtP50: Double?
        /// "spilling" | "plunging" | "shore_dump"
        public var modeledBreakerType: String?
        public var tideFt: Double?
        public var windKmh: Double?
        public var windGustKmh: Double?
        public var windFromDeg: Double?
        public var wbgtSunC: Double?
        public var noteText: String

        public init(
            appVersion: String, deviceID: String, createdAtUTC: String, targetDateCR: String,
            targetHourCR: Int, pinID: Int, pinName: String, modeledKj: Double?,
            modeledBreakFtP50: Double?, modeledBreakerType: String?, tideFt: Double?,
            windKmh: Double?, windGustKmh: Double?, windFromDeg: Double?, wbgtSunC: Double?,
            noteText: String
        ) {
            self.appVersion = appVersion
            self.deviceID = deviceID
            self.createdAtUTC = createdAtUTC
            self.targetDateCR = targetDateCR
            self.targetHourCR = targetHourCR
            self.pinID = pinID
            self.pinName = pinName
            self.modeledKj = modeledKj
            self.modeledBreakFtP50 = modeledBreakFtP50
            self.modeledBreakerType = modeledBreakerType
            self.tideFt = tideFt
            self.windKmh = windKmh
            self.windGustKmh = windGustKmh
            self.windFromDeg = windFromDeg
            self.wbgtSunC = wbgtSunC
            self.noteText = noteText
        }

        enum CodingKeys: String, CodingKey {
            case appVersion = "app_version"
            case deviceID = "device_id"
            case createdAtUTC = "created_at_utc"
            case targetDateCR = "target_date_cr"
            case targetHourCR = "target_hour_cr"
            case pinID = "pin_id"
            case pinName = "pin_name"
            case modeledKj = "modeled_kj"
            case modeledBreakFtP50 = "modeled_break_ft_p50"
            case modeledBreakerType = "modeled_breaker_type"
            case tideFt = "tide_ft"
            case windKmh = "wind_kmh"
            case windGustKmh = "wind_gust_kmh"
            case windFromDeg = "wind_from_deg"
            case wbgtSunC = "wbgt_sun_c"
            case noteText = "note_text"
        }

        /// Written by hand so a nil value is an explicit `null` (the synthesized encoder would
        /// leave the key out).
        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(appVersion, forKey: .appVersion)
            try container.encode(deviceID, forKey: .deviceID)
            try container.encode(createdAtUTC, forKey: .createdAtUTC)
            try container.encode(targetDateCR, forKey: .targetDateCR)
            try container.encode(targetHourCR, forKey: .targetHourCR)
            try container.encode(pinID, forKey: .pinID)
            try container.encode(pinName, forKey: .pinName)
            try Payload.encodeOrNull(modeledKj, .modeledKj, &container)
            try Payload.encodeOrNull(modeledBreakFtP50, .modeledBreakFtP50, &container)
            try Payload.encodeOrNull(modeledBreakerType, .modeledBreakerType, &container)
            try Payload.encodeOrNull(tideFt, .tideFt, &container)
            try Payload.encodeOrNull(windKmh, .windKmh, &container)
            try Payload.encodeOrNull(windGustKmh, .windGustKmh, &container)
            try Payload.encodeOrNull(windFromDeg, .windFromDeg, &container)
            try Payload.encodeOrNull(wbgtSunC, .wbgtSunC, &container)
            try container.encode(noteText, forKey: .noteText)
        }

        private static func encodeOrNull<T: Encodable>(
            _ value: T?, _ key: CodingKeys, _ container: inout KeyedEncodingContainer<CodingKeys>
        ) throws {
            if let value {
                try container.encode(value, forKey: key)
            } else {
                try container.encodeNil(forKey: key)
            }
        }
    }

    /// Stable bytes (sorted keys), so every retry of one note sends exactly the same body and the
    /// same hash, and a repeat after a lost answer is a harmless duplicate.
    public static func encode(_ payload: Payload) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(payload)
    }

    /// "2027-01-02T16:15:00Z": ISO-8601, UTC, whole seconds.
    public static func isoUTC(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        // ISO8601DateFormatter defaults to GMT, so the string always ends in "Z".
        return formatter.string(from: date)
    }

    // MARK: Note text

    /// Composer limit (same as the sibling app's composer rule).
    public static let maxCharacters = 4000

    /// Leading and trailing spaces and blank lines removed.
    public static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Trimmed and cut to `maxCharacters`.
    public static func cleaned(_ text: String) -> String {
        let clean = trimmed(text)
        guard clean.count > maxCharacters else { return clean }
        return trimmed(String(clean.prefix(maxCharacters)))
    }

    /// Send is enabled only for non-empty trimmed text within the limit.
    public static func canSend(_ text: String) -> Bool {
        let clean = trimmed(text)
        return !clean.isEmpty && clean.count <= maxCharacters
    }

    public static let placeholder = "What did the water look like?"

    // MARK: Drop-box request

    /// `<base>/v1/notes/<lowercase uuid>`; base without a trailing slash.
    public static func notePath(id: UUID) -> String {
        "/v1/notes/" + id.uuidString.lowercased()
    }

    /// Header names. Sending needs no key: the drop box accepts notes from anyone who has the
    /// address, and identifies a phone only by its random install number.
    public enum Header {
        public static let contentType = "Content-Type"
        public static let payloadVersion = "X-SC-Payload-Version"
        public static let installID = "X-SC-Install-ID"
        public static let bodySHA256 = "X-SC-Body-SHA256"
        public static let userAgent = "User-Agent"
    }

    public static let contentType = "application/json"
    public static let payloadVersion = "1"

    public static func userAgent(appVersion: String) -> String {
        "SamaraConditions/\(appVersion) (iOS)"
    }

    /// Request headers for one note (without the hash, which the app computes with CryptoKit).
    public static func headers(deviceID: String, appVersion: String, bodySHA256: String) -> [String: String] {
        [
            Header.contentType: contentType,
            Header.payloadVersion: payloadVersion,
            Header.installID: deviceID,
            Header.bodySHA256: bodySHA256,
            Header.userAgent: userAgent(appVersion: appVersion),
        ]
    }

    // MARK: Answers and retry

    public enum Outcome: Equatable {
        /// 200 (duplicate) or 201 (stored).
        case sent
        /// No answer, 3xx, 408, 429, 5xx, 507, anything else: keep it and try again later.
        case queued(retryAfter: TimeInterval?)
        /// 400, 409, 413, 415, 422: a definite no. Keep it on the phone; do not retry on its own.
        case rejected
    }

    /// `status == nil` means there was no answer (offline, timeout, TLS, cancelled).
    public static func classify(status: Int?, retryAfter: String?) -> Outcome {
        guard let status else { return .queued(retryAfter: nil) }
        switch status {
        case 200, 201:
            return .sent
        case 400, 409, 413, 415, 422:
            return .rejected
        default:
            return .queued(retryAfter: parseRetryAfter(retryAfter))
        }
    }

    /// Seconds form only (what the drop box sends); anything else is ignored.
    public static func parseRetryAfter(_ value: String?) -> TimeInterval? {
        guard let value else { return nil }
        guard let seconds = Int(value.trimmingCharacters(in: .whitespaces)), seconds >= 0 else { return nil }
        return TimeInterval(seconds)
    }

    public static let backoffBase: TimeInterval = 30
    public static let backoffCap: TimeInterval = 6 * 60 * 60

    /// 30 s doubling per consecutive unsuccessful attempt, capped at 6 h, never sooner than the
    /// server's `Retry-After`. `failures` counts the attempt that just failed (1 = first failure).
    public static func retryDelay(failures: Int, retryAfter: TimeInterval?) -> TimeInterval {
        let steps = max(0, min(failures - 1, 20))
        var delay = backoffBase
        for _ in 0..<steps { delay *= 2 }
        delay = min(delay, backoffCap)
        if let retryAfter { delay = max(delay, retryAfter) }
        return delay
    }

    // MARK: Status line (one line under the composer after Send)

    public enum DeliveryStatus: Equatable {
        /// No drop box is set up: the note lives on this phone only.
        case savedOnPhone
        case sent
        /// The POST did not go through; it will be retried.
        case queued
        /// The drop box refused it; it stays on this phone.
        case rejected

        public var line: String {
            switch self {
            case .savedOnPhone: return "Saved on this phone"
            case .sent: return "Sent"
            case .queued: return "Saved on this phone · will send when online"
            case .rejected: return "Saved on this phone · not sent"
            }
        }
    }

    // MARK: Attached summary (composer)

    /// "7.8 kJ · 32 ft · dump · tide 1.6 ft · wind from NE · 14 km/h · gust 24 km/h · WBGT 28.6°C".
    /// Every missing value reads "—" and keeps its unit or label, so nothing is unlabeled.
    public static func attachedSummary(
        kj: Double?, breakFt: Double?, breakerWord: String?, tideFt: Double?,
        windFromDeg: Double?, windKmh: Double?, gustKmh: Double?, wbgtSunC: Double?
    ) -> String {
        let dash = UILogicUnits.missing
        var parts: [String] = []
        parts.append(kj.map { UILogicUnits.kj($0) } ?? "\(dash) kJ")
        parts.append(breakFt.map { UILogicUnits.feet($0) } ?? "\(dash) ft")
        parts.append(breakerWord ?? dash)
        parts.append("tide " + (tideFt.map { UILogicUnits.tideFeet($0) } ?? "\(dash) ft"))
        if let windFromDeg {
            parts.append("wind from \(UILogicUnits.compass(windFromDeg))")
        } else {
            parts.append("wind from \(dash)")
        }
        parts.append(windKmh.map { "\(Int($0.rounded())) km/h" } ?? "\(dash) km/h")
        parts.append("gust " + (gustKmh.map { "\(Int($0.rounded())) km/h" } ?? "\(dash) km/h"))
        parts.append("WBGT " + (wbgtSunC.map { UILogicUnits.degreesC($0) } ?? "\(dash)°C"))
        return parts.joined(separator: " · ")
    }

    /// VoiceOver form of the summary, units spoken in full.
    public static func attachedSpoken(
        kj: Double?, breakFt: Double?, breakerSpoken: String?, tideFt: Double?,
        windFromDeg: Double?, windKmh: Double?, gustKmh: Double?, wbgtSunC: Double?
    ) -> String {
        var parts: [String] = ["Attached"]
        parts.append(kj.map { "wave energy \(UILogicUnits.spokenKj($0))" } ?? "wave energy not available")
        parts.append(breakFt.map { "break distance \(UILogicUnits.spokenFeet($0))" } ?? "break distance not available")
        if let breakerSpoken { parts.append(breakerSpoken) }
        parts.append(tideFt.map { "tide \(UILogicUnits.spokenTideFeet($0))" } ?? "tide not available")
        if let windFromDeg, let windKmh {
            parts.append(UILogicUnits.spokenWind(fromDeg: windFromDeg, kmh: windKmh, gustKmh: nil))
        } else {
            parts.append("wind not available")
        }
        if let gustKmh { parts.append("gusts \(Int(gustKmh.rounded())) kilometers per hour") }
        parts.append(wbgtSunC.map { "WBGT in sun \(UILogicUnits.spokenDegreesC($0))" } ?? "WBGT not available")
        return parts.joined(separator: ", ")
    }
}
