import Foundation
import XCTest
@testable import SamaraCore

final class UILogicFieldNoteTests: XCTestCase {
    private func example(kj: Double? = 7.8, breaker: String? = "shore_dump") -> UILogicFieldNote.Payload {
        UILogicFieldNote.Payload(
            appVersion: "1.0 (5)", deviceID: "3F2504E0-4F89-41D3-9A0C-0305E82C3301",
            createdAtUTC: UILogicFieldNote.isoUTC(Date(timeIntervalSince1970: 1_798_820_100.75)),
            targetDateCR: "2027-01-01", targetHourCR: 16, pinID: 6, pinName: "Carrillo east end",
            modeledKj: kj, modeledBreakFtP50: 32, modeledBreakerType: breaker, tideFt: 1.6,
            windKmh: 14, windGustKmh: 24, windFromDeg: 45, wbgtSunC: 28.6,
            noteText: "Example note: waves broke close to shore near low tide."
        )
    }

    private func object(_ payload: UILogicFieldNote.Payload) throws -> [String: Any] {
        let data = try UILogicFieldNote.encode(payload)
        let parsed = try JSONSerialization.jsonObject(with: data)
        return try XCTUnwrap(parsed as? [String: Any])
    }

    func testPayloadHasExactlyTheSixteenSpecKeys() throws {
        let json = try object(example())
        XCTAssertEqual(UILogicFieldNote.payloadKeys.count, 16)
        XCTAssertEqual(Set(json.keys), Set(UILogicFieldNote.payloadKeys))
        XCTAssertEqual(json.count, 16)
        XCTAssertNil(json["delivered"])
        XCTAssertNil(json["id"])
        XCTAssertEqual(json["pin_id"] as? Int, 6)
        XCTAssertEqual(json["target_hour_cr"] as? Int, 16)
        XCTAssertEqual(json["target_date_cr"] as? String, "2027-01-01")
        XCTAssertEqual(json["modeled_breaker_type"] as? String, "shore_dump")
        XCTAssertEqual(json["modeled_kj"] as? Double, 7.8)
    }

    func testMissingValuesAreExplicitNull() throws {
        var payload = example(kj: nil, breaker: nil)
        payload.tideFt = nil
        payload.windKmh = nil
        payload.windGustKmh = nil
        payload.windFromDeg = nil
        payload.wbgtSunC = nil
        payload.modeledBreakFtP50 = nil
        let json = try object(payload)
        XCTAssertEqual(json.count, 16)
        let nullable = [
            "modeled_kj", "modeled_break_ft_p50", "modeled_breaker_type", "tide_ft",
            "wind_kmh", "wind_gust_kmh", "wind_from_deg", "wbgt_sun_c",
        ]
        for key in nullable {
            XCTAssertTrue(json[key] is NSNull, "\(key) should be null")
        }
        let text = String(decoding: try UILogicFieldNote.encode(payload), as: UTF8.self)
        XCTAssertTrue(text.contains("\"modeled_kj\":null"))
    }

    func testEncodingIsStableAndRoundTrips() throws {
        let first = try UILogicFieldNote.encode(example())
        let second = try UILogicFieldNote.encode(example())
        XCTAssertEqual(first, second)
        let decoded = try JSONDecoder().decode(UILogicFieldNote.Payload.self, from: first)
        XCTAssertEqual(decoded, example())
    }

    func testCreatedAtIsISO8601UTCWholeSeconds() throws {
        let text = UILogicFieldNote.isoUTC(Date(timeIntervalSince1970: 1_798_820_100.75))
        XCTAssertEqual(text, "2027-01-01T16:15:00Z")
        let json = try object(example())
        XCTAssertEqual(json["created_at_utc"] as? String, "2027-01-01T16:15:00Z")
        let pattern = "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$"
        XCTAssertNotNil(text.range(of: pattern, options: .regularExpression))
    }

    func testTrimmingAndLimit() {
        XCTAssertEqual(UILogicFieldNote.trimmed("  \n Waves broke early. \n\n "), "Waves broke early.")
        XCTAssertFalse(UILogicFieldNote.canSend(""))
        XCTAssertFalse(UILogicFieldNote.canSend("   \n\t "))
        XCTAssertTrue(UILogicFieldNote.canSend(" a "))
        let long = String(repeating: "x", count: UILogicFieldNote.maxCharacters + 10)
        XCTAssertFalse(UILogicFieldNote.canSend(long))
        XCTAssertEqual(UILogicFieldNote.cleaned(long).count, UILogicFieldNote.maxCharacters)
        XCTAssertEqual(UILogicFieldNote.cleaned("  ok  "), "ok")
    }

    func testRequestShape() {
        let id = UUID(uuidString: "3F2504E0-4F89-41D3-9A0C-0305E82C3301") ?? UUID()
        XCTAssertEqual(UILogicFieldNote.notePath(id: id), "/v1/notes/3f2504e0-4f89-41d3-9a0c-0305e82c3301")
        let headers = UILogicFieldNote.headers(deviceID: "DEVICE", appVersion: "1.0 (5)", bodySHA256: "abc")
        XCTAssertEqual(headers["Content-Type"], "application/json")
        XCTAssertEqual(headers["X-SC-Payload-Version"], "1")
        XCTAssertEqual(headers["X-SC-Install-ID"], "DEVICE")
        XCTAssertEqual(headers["X-SC-Body-SHA256"], "abc")
        XCTAssertEqual(headers["User-Agent"], "SamaraConditions/1.0 (5) (iOS)")
        XCTAssertNil(headers["Authorization"])
    }

    func testClassification() {
        XCTAssertEqual(UILogicFieldNote.classify(status: 201, retryAfter: nil), .sent)
        XCTAssertEqual(UILogicFieldNote.classify(status: 200, retryAfter: nil), .sent)
        for status in [400, 409, 413, 415, 422] {
            XCTAssertEqual(UILogicFieldNote.classify(status: status, retryAfter: nil), .rejected)
        }
        XCTAssertEqual(UILogicFieldNote.classify(status: nil, retryAfter: nil), .queued(retryAfter: nil))
        XCTAssertEqual(UILogicFieldNote.classify(status: 503, retryAfter: "90"), .queued(retryAfter: 90))
        XCTAssertEqual(UILogicFieldNote.classify(status: 507, retryAfter: " 3600 "), .queued(retryAfter: 3600))
        XCTAssertEqual(UILogicFieldNote.classify(status: 302, retryAfter: nil), .queued(retryAfter: nil))
        XCTAssertEqual(UILogicFieldNote.classify(status: 429, retryAfter: "soon"), .queued(retryAfter: nil))
    }

    func testBackoff() {
        XCTAssertEqual(UILogicFieldNote.retryDelay(failures: 1, retryAfter: nil), 30)
        XCTAssertEqual(UILogicFieldNote.retryDelay(failures: 2, retryAfter: nil), 60)
        XCTAssertEqual(UILogicFieldNote.retryDelay(failures: 4, retryAfter: nil), 240)
        XCTAssertEqual(UILogicFieldNote.retryDelay(failures: 50, retryAfter: nil), 6 * 3600)
        XCTAssertEqual(UILogicFieldNote.retryDelay(failures: 1, retryAfter: 120), 120)
        XCTAssertEqual(UILogicFieldNote.retryDelay(failures: 0, retryAfter: nil), 30)
    }

    func testStatusLines() {
        XCTAssertEqual(UILogicFieldNote.DeliveryStatus.savedOnPhone.line, "Saved on this phone")
        XCTAssertEqual(UILogicFieldNote.DeliveryStatus.sent.line, "Sent")
        XCTAssertEqual(UILogicFieldNote.DeliveryStatus.queued.line, "Saved on this phone · will send when online")
        XCTAssertEqual(UILogicFieldNote.DeliveryStatus.rejected.line, "Saved on this phone · not sent")
    }

    func testAttachedSummaryCarriesUnits() {
        let full = UILogicFieldNote.attachedSummary(
            kj: 7.8, breakFt: 32, breakerWord: "dump", tideFt: 1.6,
            windFromDeg: 45, windKmh: 14, gustKmh: 24, wbgtSunC: 28.6
        )
        XCTAssertEqual(full, "7.8 kJ · 32 ft · dump · tide 1.6 ft · wind from NE · 14 km/h · gust 24 km/h · WBGT 28.6°C")
        let empty = UILogicFieldNote.attachedSummary(
            kj: nil, breakFt: nil, breakerWord: nil, tideFt: nil,
            windFromDeg: nil, windKmh: nil, gustKmh: nil, wbgtSunC: nil
        )
        XCTAssertEqual(empty, "— kJ · — ft · — · tide — ft · wind from — · — km/h · gust — km/h · WBGT —°C")
        let spoken = UILogicFieldNote.attachedSpoken(
            kj: 7.8, breakFt: 32, breakerSpoken: "shore dump", tideFt: 1.6,
            windFromDeg: 45, windKmh: 14, gustKmh: 24, wbgtSunC: 28.6
        )
        XCTAssertTrue(spoken.contains("7.8 kilojoules"))
        XCTAssertTrue(spoken.contains("32 feet"))
        XCTAssertTrue(spoken.contains("28.6 degrees Celsius"))
        XCTAssertTrue(spoken.contains("kilometers per hour"))
    }

    func testNoBannedOrJudgmentWords() {
        let strings = [
            UILogicFieldNote.placeholder,
            UILogicFieldNote.DeliveryStatus.savedOnPhone.line,
            UILogicFieldNote.DeliveryStatus.sent.line,
            UILogicFieldNote.DeliveryStatus.queued.line,
            UILogicFieldNote.DeliveryStatus.rejected.line,
        ]
        for text in strings {
            let lower = text.lowercased()
            for banned in ["calm", "normal", "low tide only", "scrub", "big"] {
                XCTAssertFalse(lower.contains(banned), "\(text) contains \(banned)")
            }
        }
    }
}
