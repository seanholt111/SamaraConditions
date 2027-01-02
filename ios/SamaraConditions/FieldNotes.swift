import CryptoKit
import Foundation
import SamaraCore
import SwiftUI

// Build 5 field notes: the note model, the local store (saved on the phone first, always) and
// the drop-box client. Pure rules (payload keys, JSON, trimming, answer classification,
// backoff, status lines) live in SamaraCore/UILogicFieldNote.swift and are tested on Linux.

// MARK: - Configuration

enum FieldNoteConfig {
    /// Base address of the field-note drop box, with no trailing slash and no path.
    /// No drop box (Worker) is deployed for this app yet: set this at merge / deploy time.
    /// While it is nil, notes are saved on this phone only and nothing is ever posted.
    ///
    /// Sending needs no key. Each note is `POST <endpoint>/v1/notes/<lowercase uuid>` with the
    /// headers `Content-Type: application/json`, `X-SC-Payload-Version: 1`,
    /// `X-SC-Install-ID: <device id>`, `X-SC-Body-SHA256: <hex SHA-256 of the body>` and
    /// `User-Agent: SamaraConditions/<version> (iOS)`. The read key for collecting notes never
    /// goes in the app.
    static let endpoint: URL? = nil

    /// UserDefaults key of the random per-install id (a UUID string; no names, no hardware ids).
    static let deviceIDKey = "fieldNoteDeviceID"
}

// MARK: - Model

struct FieldNote: Codable, Identifiable, Equatable {
    var id: UUID
    var appVersion: String
    /// Random per-install UUID string kept in UserDefaults; no names, no hardware identifiers.
    var deviceID: String
    var createdAtUTC: Date
    /// "2027-01-01"
    var targetDateCR: String
    /// 0…23
    var targetHourCR: Int
    var pinID: Int
    var pinName: String
    var modeledKj: Double?
    var modeledBreakFtP50: Double?
    /// "spilling" | "plunging" | "shore_dump"
    var modeledBreakerType: String?
    var tideFt: Double?
    var windKmh: Double?
    var windGustKmh: Double?
    var windFromDeg: Double?
    var wbgtSunC: Double?
    var noteText: String
    /// Local bookkeeping only; NOT part of the posted payload.
    var delivered: Bool

    /// Exactly the 16 posted keys (no `id`, no `delivered`).
    var payload: UILogicFieldNote.Payload {
        UILogicFieldNote.Payload(
            appVersion: appVersion,
            deviceID: deviceID,
            createdAtUTC: UILogicFieldNote.isoUTC(createdAtUTC),
            targetDateCR: targetDateCR,
            targetHourCR: targetHourCR,
            pinID: pinID,
            pinName: pinName,
            modeledKj: modeledKj,
            modeledBreakFtP50: modeledBreakFtP50,
            modeledBreakerType: modeledBreakerType,
            tideFt: tideFt,
            windKmh: windKmh,
            windGustKmh: windGustKmh,
            windFromDeg: windFromDeg,
            wbgtSunC: wbgtSunC,
            noteText: noteText
        )
    }
}

extension BreakerKind {
    /// Contract string for `modeled_breaker_type`.
    var fieldNoteContract: String {
        contract
    }
}

/// The modeled values a note attaches, read from the snapshot at one day / hour / pin.
/// Missing values stay nil; nothing is invented.
struct FieldNoteAttachment: Equatable {
    var pinName: String?
    var kj: Double?
    var breakFtP50: Double?
    var breaker: BreakerKind?
    var tideFt: Double?
    var windKmh: Double?
    var windGustKmh: Double?
    var windFromDeg: Double?
    var wbgtSunC: Double?

    init(snapshot: BeachSnapshot?, dayID: String, hour: Int, pinID: Int) {
        pinName = snapshot?.pin(pinID)?.name
        guard let day = snapshot?.day(id: dayID) else { return }
        let pinHour: PinHourVM = day.pin(pinID).hour(hour)
        let bay: BayHourVM = day.bayHour(hour)
        kj = pinHour.kj
        breakFtP50 = pinHour.breakP50
        breaker = pinHour.breaker
        tideFt = bay.tideFt
        windKmh = bay.windKmh
        windGustKmh = bay.windGustKmh
        windFromDeg = bay.windFromDeg
        wbgtSunC = bay.wbgtSunC
    }

    /// "7.8 kJ · 32 ft · dump · tide 1.6 ft · wind from NE · 14 km/h · gust 24 km/h · WBGT 28.6°C"
    var summary: String {
        UILogicFieldNote.attachedSummary(
            kj: kj, breakFt: breakFtP50, breakerWord: breaker?.word, tideFt: tideFt,
            windFromDeg: windFromDeg, windKmh: windKmh, gustKmh: windGustKmh, wbgtSunC: wbgtSunC
        )
    }

    var spoken: String {
        UILogicFieldNote.attachedSpoken(
            kj: kj, breakFt: breakFtP50, breakerSpoken: breaker?.spoken, tideFt: tideFt,
            windFromDeg: windFromDeg, windKmh: windKmh, gustKmh: windGustKmh, wbgtSunC: wbgtSunC
        )
    }
}

// MARK: - Store

/// Field notes on this phone. Created by `SamaraApp` as a `@StateObject` and injected with
/// `.environmentObject`.
///
/// `save` always writes the note to Application Support/SamaraConditions/field-notes.json first
/// (atomic write), so it shows on the past-day view at once. Only then, if a drop box is set up
/// (`FieldNoteConfig.endpoint`), it is posted; a note that did not go through stays queued and is
/// tried again by `retryPending()` with a 30 s … 6 h backoff. A definite refusal (HTTP 400, 409,
/// 413, 415, 422) keeps the note on the phone and is not retried on its own.
///
/// UI-test mode (`-use-fixture`, `-ui-state`, `-fixture`): notes live in memory only; no file,
/// no network. `-seed-note 1` pre-loads one example note. `-note-stub sent|offline|rejected`
/// makes sending answer that way without any network (default: no drop box configured).
@MainActor
final class FieldNoteStore: ObservableObject {
    @Published private(set) var notes: [FieldNote] = []

    private enum StubAnswer { case sent, offline, rejected }

    /// What is written to disk: the notes plus the retry bookkeeping.
    private struct StoredFile: Codable {
        var version: Int
        var notes: [FieldNote]
        var rejectedIDs: [UUID]
        var consecutiveFailures: Int
        var nextAttemptAt: Date?
    }

    private let inMemory: Bool
    private let stub: StubAnswer?
    private let fileURL: URL?
    private let deviceID: String
    private let appVersion: String
    private var rejectedIDs: Set<UUID> = []
    private var consecutiveFailures: Int = 0
    private var nextAttemptAt: Date?
    private var inFlight: Set<UUID> = []
    private var retrying = false

    init() {
        let args: [String] = ProcessInfo.processInfo.arguments
        let testing: Bool = args.contains("-use-fixture") || args.contains("-ui-state") || args.contains("-fixture")
        inMemory = testing
        appVersion = FieldNoteStore.currentAppVersion()
        if testing {
            deviceID = "00000000-0000-4000-8000-000000000000"
            fileURL = nil
            stub = FieldNoteStore.stubAnswer(args)
            if FieldNoteStore.argument("-seed-note", in: args) == "1" {
                notes = [FieldNoteStore.exampleNote(deviceID: deviceID, appVersion: appVersion)]
            }
            return
        }
        stub = nil
        deviceID = FieldNoteStore.loadDeviceID()
        let base: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let file: URL = base
            .appendingPathComponent("SamaraConditions", isDirectory: true)
            .appendingPathComponent("field-notes.json")
        fileURL = file
        load(from: file)
    }

    // MARK: Reading

    /// Notes about one Costa Rica day, oldest first.
    func notes(on dayID: String) -> [FieldNote] {
        self.notes
            .filter { $0.targetDateCR == dayID }
            .sorted { $0.createdAtUTC < $1.createdAtUTC }
    }

    func hasNote(on dayID: String) -> Bool {
        self.notes.contains { $0.targetDateCR == dayID }
    }

    /// True when notes are posted to a drop box (or, in UI tests, a `-note-stub` is set).
    var endpointConfigured: Bool {
        if inMemory { return stub != nil }
        return FieldNoteConfig.endpoint != nil
    }

    /// The one status line the composer shows for this note.
    func status(of note: FieldNote) -> UILogicFieldNote.DeliveryStatus {
        if note.delivered { return .sent }
        if !endpointConfigured { return .savedOnPhone }
        if rejectedIDs.contains(note.id) { return .rejected }
        return .queued
    }

    // MARK: Writing

    @discardableResult
    func save(text: String, context: AppModel.NoteContext, snapshot: BeachSnapshot?) async -> FieldNote {
        let hour: Int = min(max(context.hour, 0), 23)
        let attached = FieldNoteAttachment(snapshot: snapshot, dayID: context.dayID, hour: hour, pinID: context.pinID)
        let note = FieldNote(
            id: UUID(),
            appVersion: appVersion,
            deviceID: deviceID,
            createdAtUTC: Date(),
            targetDateCR: context.dayID,
            targetHourCR: hour,
            pinID: context.pinID,
            pinName: attached.pinName ?? "Pin \(context.pinID)",
            modeledKj: attached.kj,
            modeledBreakFtP50: attached.breakFtP50,
            modeledBreakerType: attached.breaker?.fieldNoteContract,
            tideFt: attached.tideFt,
            windKmh: attached.windKmh,
            windGustKmh: attached.windGustKmh,
            windFromDeg: attached.windFromDeg,
            wbgtSunC: attached.wbgtSunC,
            noteText: UILogicFieldNote.cleaned(text),
            delivered: false
        )
        // Saved on the phone first, always.
        notes.append(note)
        persist()
        guard endpointConfigured else { return note }
        let outcome: UILogicFieldNote.Outcome = await deliver(note)
        record(outcome, for: note.id)
        return self.notes.first { $0.id == note.id } ?? note
    }

    /// Sends every queued note, oldest first. Called when the app returns to the foreground.
    /// Honors the saved backoff; stops the pass at the first note that does not go through.
    func retryPending() async {
        guard endpointConfigured, !retrying else { return }
        if let nextAttemptAt, nextAttemptAt > Date() { return }
        retrying = true
        defer { retrying = false }
        let pending: [FieldNote] = self.notes
            .filter { !$0.delivered && !rejectedIDs.contains($0.id) && !inFlight.contains($0.id) }
            .sorted { $0.createdAtUTC < $1.createdAtUTC }
        for note in pending {
            let outcome: UILogicFieldNote.Outcome = await deliver(note)
            record(outcome, for: note.id)
            if case .queued = outcome { break }
        }
    }

    // MARK: Delivery

    private func deliver(_ note: FieldNote) async -> UILogicFieldNote.Outcome {
        inFlight.insert(note.id)
        defer { inFlight.remove(note.id) }
        if inMemory {
            switch stub {
            case .some(.sent): return .sent
            case .some(.rejected): return .rejected
            case .some(.offline), .none: return .queued(retryAfter: nil)
            }
        }
        guard let endpoint = FieldNoteConfig.endpoint else { return .queued(retryAfter: nil) }
        return await FieldNoteDropBox.post(note, to: endpoint)
    }

    private func record(_ outcome: UILogicFieldNote.Outcome, for id: UUID) {
        switch outcome {
        case .sent:
            if let index = notes.firstIndex(where: { $0.id == id }) {
                notes[index].delivered = true
            }
            consecutiveFailures = 0
            nextAttemptAt = nil
        case .rejected:
            rejectedIDs.insert(id)
        case .queued(let retryAfter):
            consecutiveFailures += 1
            let delay: TimeInterval = UILogicFieldNote.retryDelay(failures: consecutiveFailures, retryAfter: retryAfter)
            nextAttemptAt = Date().addingTimeInterval(delay)
        }
        persist()
    }

    // MARK: File

    private func load(from file: URL) {
        guard let data = try? Data(contentsOf: file) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let stored = try? decoder.decode(StoredFile.self, from: data) {
            notes = stored.notes
            rejectedIDs = Set(stored.rejectedIDs)
            consecutiveFailures = stored.consecutiveFailures
            nextAttemptAt = stored.nextAttemptAt
        } else if let list = try? decoder.decode([FieldNote].self, from: data) {
            notes = list
        }
    }

    private func persist() {
        guard !inMemory, let fileURL else { return }
        let stored = StoredFile(
            version: 1,
            notes: notes,
            rejectedIDs: Array(rejectedIDs),
            consecutiveFailures: consecutiveFailures,
            nextAttemptAt: nextAttemptAt
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data: Data = try encoder.encode(stored)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            // Keep the in-memory copy; the next save tries the file again. Note text is never logged.
        }
    }

    // MARK: Helpers

    private static func argument(_ flag: String, in args: [String]) -> String? {
        guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }

    private static func stubAnswer(_ args: [String]) -> StubAnswer? {
        switch argument("-note-stub", in: args) {
        case .some("sent"): return .sent
        case .some("offline"): return .offline
        case .some("rejected"): return .rejected
        default: return nil
        }
    }

    private static func loadDeviceID() -> String {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: FieldNoteConfig.deviceIDKey), UUID(uuidString: saved) != nil {
            return saved
        }
        let fresh: String = UUID().uuidString
        defaults.set(fresh, forKey: FieldNoteConfig.deviceIDKey)
        return fresh
    }

    private static func currentAppVersion() -> String {
        let info: [String: Any] = Bundle.main.infoDictionary ?? [:]
        let short: String = (info["CFBundleShortVersionString"] as? String) ?? "0"
        let build: String = (info["CFBundleVersion"] as? String) ?? "0"
        return "\(short) (\(build))"
    }

    /// `-seed-note 1`: one example note on 2027-01-01 at 16:00, pin 6. No model values attached
    /// (the seed has no snapshot, and values are never made up).
    private static func exampleNote(deviceID: String, appVersion: String) -> FieldNote {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime]
        let created: Date = parser.date(from: "2027-01-01T23:10:00Z") ?? Date(timeIntervalSince1970: 1_798_845_000)
        return FieldNote(
            id: UUID(uuidString: "5EED0000-0000-4000-8000-000000000001") ?? UUID(),
            appVersion: appVersion,
            deviceID: deviceID,
            createdAtUTC: created,
            targetDateCR: "2027-01-01",
            targetHourCR: 16,
            pinID: 6,
            pinName: "Carrillo east end",
            modeledKj: nil,
            modeledBreakFtP50: nil,
            modeledBreakerType: nil,
            tideFt: nil,
            windKmh: nil,
            windGustKmh: nil,
            windFromDeg: nil,
            wbgtSunC: nil,
            noteText: "Example note: waves broke close to shore near low tide.",
            delivered: false
        )
    }
}

// MARK: - Drop-box client

/// One HTTPS POST per attempt, never a redirect, never a throw. Body and note text are never
/// logged.
enum FieldNoteDropBox {
    static let requestTimeout: TimeInterval = 20

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = FieldNoteDropBox.requestTimeout
        configuration.timeoutIntervalForResource = 60
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    static func post(_ note: FieldNote, to endpoint: URL) async -> UILogicFieldNote.Outcome {
        guard let body = try? UILogicFieldNote.encode(note.payload) else { return .rejected }
        let base: String = endpoint.absoluteString.hasSuffix("/")
            ? String(endpoint.absoluteString.dropLast())
            : endpoint.absoluteString
        guard let url = URL(string: base + UILogicFieldNote.notePath(id: note.id)) else { return .rejected }
        var request = URLRequest(url: url, timeoutInterval: requestTimeout)
        request.httpMethod = "POST"
        let headers: [String: String] = UILogicFieldNote.headers(
            deviceID: note.deviceID, appVersion: note.appVersion, bodySHA256: sha256Hex(body)
        )
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        do {
            let (_, response) = try await session.upload(for: request, from: body)
            guard let http = response as? HTTPURLResponse else {
                return UILogicFieldNote.classify(status: nil, retryAfter: nil)
            }
            return UILogicFieldNote.classify(
                status: http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After")
            )
        } catch {
            return UILogicFieldNote.classify(status: nil, retryAfter: nil)
        }
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Refuses every redirect, so a 3xx comes back as the answer (classified as queued).
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}
