import Foundation

/// Build 5 UI logic for Weather History (Job B). Pure layout math and strings, Foundation only.
/// Every visible and spoken number states its unit (rule of Jan 2 2027). No judgment words:
/// the two computed quick jumps are named by what they are, `Highest day peak` and `Lowest day peak`.
public enum UILogicHistory {
    // MARK: Calendar layout

    /// Weekday header, Sunday first.
    public static let weekdayLetters = ["S", "M", "T", "W", "T", "F", "S"]

    /// Sunday-first rows of 7 slots. `firstWeekday` is 0 = Sunday … 6 = Saturday for day index 0;
    /// each slot holds a day index (0..<dayCount) or nil for padding. Dec 5 2026 is a Saturday, so
    /// `calendarRows(firstWeekday: 6, dayCount: 27)` puts index 0 in the last slot of row 0.
    public static func calendarRows(firstWeekday: Int, dayCount: Int) -> [[Int?]] {
        guard dayCount > 0 else { return [] }
        let lead = ((firstWeekday % 7) + 7) % 7
        let slots = (0..<dayCount).map { (slot: lead + $0, index: $0) }
        return rows(slots: slots)
    }

    /// One month of the calendar: its title and its own Sunday-first rows.
    public struct MonthBlock: Equatable {
        /// "December 2026"
        public var title: String
        /// Slots hold indices into the caller's full day list (not month-relative).
        public var rows: [[Int?]]

        public init(title: String, rows: [[Int?]]) {
            self.title = title
            self.rows = rows
        }
    }

    /// Splits consecutive local-midnight dates (oldest first) into month blocks. Each month starts
    /// a fresh grid so its title sits above it. A day missing from the list leaves an empty slot
    /// instead of shifting the later days to the wrong weekday.
    public static func monthBlocks(dates: [Date], calendar: Calendar) -> [MonthBlock] {
        var blocks: [MonthBlock] = []
        var groupStart = 0
        while groupStart < dates.count {
            let key = monthKey(dates[groupStart], calendar)
            var end = groupStart
            while end < dates.count, monthKey(dates[end], calendar) == key { end += 1 }
            let first = dates[groupStart]
            let firstDay = calendar.component(.day, from: first)
            let lead = calendar.component(.weekday, from: first) - 1
            var slots: [(slot: Int, index: Int)] = []
            for position in groupStart..<end {
                let day = calendar.component(.day, from: dates[position])
                slots.append((slot: lead + (day - firstDay), index: position))
            }
            blocks.append(MonthBlock(title: monthTitle(first, calendar), rows: rows(slots: slots)))
            groupStart = end
        }
        return blocks
    }

    /// "December 2026"
    public static func monthTitle(_ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }

    private static func monthKey(_ date: Date, _ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return (parts.year ?? 0) * 100 + (parts.month ?? 0)
    }

    private static func rows(slots: [(slot: Int, index: Int)]) -> [[Int?]] {
        guard let last = slots.map({ $0.slot }).max(), last >= 0 else { return [] }
        let rowCount = last / 7 + 1
        var grid: [[Int?]] = Array(repeating: Array(repeating: nil, count: 7), count: rowCount)
        for item in slots where item.slot >= 0 {
            grid[item.slot / 7][item.slot % 7] = item.index
        }
        return grid
    }

    // MARK: Bar scale (FIXED, shared by every cell and the sparkline; spec Rev 2b)

    /// Top of the fixed History scale, from the design token. Never set from the data.
    public static var scaleTop: Double { UILogicKjScale.historySparklineMax }

    /// Bar height as a fraction of the fixed top, 0…1. Values above the top clamp to 1 (the
    /// cell still prints the true value, the sparkline adds a `▲ n kJ` cap). Missing → 0.
    public static func barFraction(_ value: Double?, top: Double = scaleTop) -> Double {
        guard let value, value.isFinite else { return 0 }
        return UILogicKjScale.fraction(value, top: top)
    }

    /// True when the value is drawn clamped at the top edge.
    public static func isClamped(_ value: Double?, top: Double = scaleTop) -> Bool {
        guard let value, value.isFinite else { return false }
        return UILogicKjScale.isClamped(value, top: top)
    }

    // MARK: Highest / lowest

    /// Index of the highest value; ties go to the most recent (largest index).
    public static func highestIndex(_ peaks: [Double?], among candidates: [Int]? = nil) -> Int? {
        pick(peaks, among: candidates) { $0 >= $1 }
    }

    /// Index of the lowest value; ties go to the most recent (largest index).
    public static func lowestIndex(_ peaks: [Double?], among candidates: [Int]? = nil) -> Int? {
        pick(peaks, among: candidates) { $0 <= $1 }
    }

    private static func pick(_ peaks: [Double?], among candidates: [Int]?, better: (Double, Double) -> Bool) -> Int? {
        var best: (index: Int, value: Double)?
        for index in candidates ?? Array(peaks.indices) where peaks.indices.contains(index) {
            guard let value = peaks[index], value.isFinite else { continue }
            if let current = best {
                if better(value, current.value) { best = (index, value) }
            } else {
                best = (index, value)
            }
        }
        return best?.index
    }

    // MARK: Quick jumps

    public enum JumpKind: Equatable {
        case highest, lowest, recent

        /// Card caption. "day peak" = daylight hours (spec Rev 2); the half-width card has room.
        public var caption: String {
            switch self {
            case .highest: return "Highest day peak"
            case .lowest: return "Lowest day peak"
            case .recent: return "Hindcast"
            }
        }

        /// VoiceOver caption (units spoken in full).
        public var spokenCaption: String {
            switch self {
            case .highest: return "Highest day peak"
            case .lowest: return "Lowest day peak"
            case .recent: return "Hindcast"
            }
        }
    }

    public struct Jump: Equatable {
        public var kind: JumpKind
        /// Index into the day list.
        public var index: Int

        public init(kind: JumpKind, index: Int) {
            self.kind = kind
            self.index = index
        }
    }

    /// Up to four cards: highest and lowest daily peak among past days (ties → most recent), then
    /// the two most recent past days (most recent first). `ids` are "yyyy-MM-dd", oldest first;
    /// only ids before `todayID` count as past.
    public static func quickJumps(ids: [String], peaks: [Double?], todayID: String) -> [Jump] {
        let past = ids.indices.filter { ids[$0] < todayID }
        var jumps: [Jump] = []
        if let high = highestIndex(peaks, among: past) { jumps.append(Jump(kind: .highest, index: high)) }
        if let low = lowestIndex(peaks, among: past) { jumps.append(Jump(kind: .lowest, index: low)) }
        for index in past.suffix(2).reversed() { jumps.append(Jump(kind: .recent, index: index)) }
        return jumps
    }

    // MARK: Sparkline

    /// The last `length` entries of a list of `count`.
    public static func lastSlice(count: Int, length: Int = 30) -> Range<Int> {
        let size = Swift.max(count, 0)
        return Swift.max(0, size - Swift.max(length, 0))..<size
    }

    /// "Day peak kJ · last 29 days" (peak = daylight hours, 06:00–18:00).
    public static func sparklineTitle(dayCount: Int) -> String {
        "Day peak kJ · last \(dayPhrase(dayCount))"
    }

    /// Top reference tick from the token, e.g. "10 kJ". The bottom tick is a bare "0".
    public static var sparklineTopTick: String { UILogicKjScale.historyTopTickLabel }

    /// Cap for the highest point above the fixed top: its index and "▲ 12 kJ" (true value).
    /// nil when every point fits.
    public static func sparklineCap(values: [Double?], top: Double = scaleTop) -> (index: Int, label: String)? {
        let finite: [Double?] = values.map { value in
            guard let value, value.isFinite else { return nil }
            return value
        }
        guard let cap = UILogicKjScale.capHour(values: finite, top: top),
              let label = UILogicKjScale.capLabel(peak: cap.value, top: top) else { return nil }
        return (index: cap.hour, label: label)
    }

    public static let sparklineBottomTick = "0"

    /// "Daily daylight peak wave energy, last 29 days, 2 to 6 kilojoules" (true values).
    public static func sparklineSummary(peaks: [Double?]) -> String {
        let head = "Daily daylight peak wave energy, last \(dayPhrase(peaks.count))"
        let values = peaks.compactMap { $0 }.filter { $0.isFinite }
        guard let low = values.min(), let high = values.max() else { return "\(head), no values" }
        let lowWhole = Int(low.rounded())
        let highWhole = Int(high.rounded())
        if lowWhole == highWhole { return "\(head), \(spokenWholeKj(high))" }
        return "\(head), \(lowWhole) to \(highWhole) kilojoules"
    }

    private static func dayPhrase(_ count: Int) -> String {
        count == 1 ? "1 day" : "\(count) days"
    }

    // MARK: Cell and card strings

    /// Calendar cell value: "11 kJ", or "—" when the pin has no value that day.
    public static func cellValue(_ peak: Double?) -> String {
        guard let peak, peak.isFinite else { return UILogicUnits.missing }
        return UILogicUnits.kjWhole(peak)
    }

    /// "6 kilojoules", matching the whole-number cell text.
    public static func spokenWholeKj(_ value: Double) -> String {
        let whole = Int(value.rounded())
        return whole == 1 ? "1 kilojoule" : "\(whole) kilojoules"
    }

    /// "Thursday December 31, day peak 6 kilojoules at Carrillo east end, has a field note"
    public static func cellLabel(daySpoken: String, peak: Double?, pinName: String, hasNote: Bool, isToday: Bool) -> String {
        var text = daySpoken
        if isToday { text += ", today" }
        if let peak, peak.isFinite {
            text += ", day peak \(spokenWholeKj(peak)) at \(pinName)"
        } else {
            text += ", no day peak value at \(pinName)"
        }
        if hasNote { text += ", has a field note" }
        return text
    }

    /// Quick-jump value: "6.5 kJ" or "—".
    public static func jumpValue(_ peak: Double?) -> String {
        guard let peak, peak.isFinite else { return UILogicUnits.missing }
        return UILogicUnits.kj(peak)
    }

    /// "Thu 31 Dec · 6.5 kJ"
    public static func jumpLine(pillDate: String, peak: Double?) -> String {
        "\(pillDate) · \(jumpValue(peak))"
    }

    /// "Highest day peak, Thursday December 31, Carrillo east end, 6.5 kilojoules"
    public static func jumpLabel(kind: JumpKind, daySpoken: String, pinName: String, peak: Double?) -> String {
        let value: String
        if let peak, peak.isFinite {
            value = UILogicUnits.spokenKj(peak)
        } else {
            value = "no value"
        }
        return "\(kind.spokenCaption), \(daySpoken), \(pinName), \(value)"
    }

    // MARK: Day selection across reloads

    /// The day id the Day screen shows. `selected` is the chosen day (nil = today). A chosen day
    /// is kept for as long as it is still in `available` (forecast and hindcast day ids), so a
    /// refresh, a reload or a saved field note never moves a hindcast or forecast day back to
    /// today. Only when nothing is chosen, or the chosen day is no longer available, does it fall
    /// back to `today`, and then to `fallback` (the first forecast day) when today is missing too.
    /// Returns nil when none of those is available.
    public static func shownDayID(selected: String?, available: [String], today: String, fallback: String?) -> String? {
        if let selected, available.contains(selected) { return selected }
        if available.contains(today) { return today }
        if let fallback, available.contains(fallback) { return fallback }
        return nil
    }

    // MARK: Hindcast footer

    public static let notePrefix = "Note (logged):"

    /// "Car E · 4:00p"
    public static func noteMeta(pinShortName: String, hour: Int) -> String {
        "\(pinShortName) · \(UILogicUnits.chipClock(hour: hour))"
    }

    /// "Field note, logged, Carrillo east end at 4 PM: <text>"
    public static func noteLabel(pinName: String, hour: Int, text: String) -> String {
        "Field note, logged, \(pinName) at \(UILogicUnits.spokenHour(hour)): \(text)"
    }
}
