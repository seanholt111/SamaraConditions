import XCTest
@testable import SamaraCore

final class UILogicHistoryTests: XCTestCase {
    private func days(from start: String, count: Int) -> [Date] {
        let formatter = DateFormatter()
        formatter.calendar = CostaRica.calendar
        formatter.timeZone = CostaRica.zone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let first = formatter.date(from: start) else { return [] }
        return (0..<count).map { CostaRica.dayOffset($0, from: first) }
    }

    func testCalendarRowsDec5IsSaturday() {
        let rows = UILogicHistory.calendarRows(firstWeekday: 6, dayCount: 27) // Dec 5 … Dec 31
        XCTAssertEqual(rows.count, 5)
        XCTAssertEqual(rows[0], [nil, nil, nil, nil, nil, nil, 0])
        XCTAssertEqual(rows[1], [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(rows[4], [22, 23, 24, 25, 26, nil, nil]) // Dec 27 … Dec 31 (Thu)
        XCTAssertTrue(rows.allSatisfy { $0.count == 7 })
        XCTAssertEqual(UILogicHistory.calendarRows(firstWeekday: 0, dayCount: 7), [[0, 1, 2, 3, 4, 5, 6]])
        XCTAssertEqual(UILogicHistory.calendarRows(firstWeekday: 3, dayCount: 0), [])
    }

    func testMonthBlocksDec5ThroughJan2() {
        let dates = days(from: "2026-12-05", count: 29) // Dec 5 2026 … Jan 2 2027
        XCTAssertEqual(dates.count, 29)
        let blocks = UILogicHistory.monthBlocks(dates: dates, calendar: CostaRica.calendar)
        XCTAssertEqual(blocks.map(\.title), ["December 2026", "January 2027"])
        XCTAssertEqual(blocks[0].rows.first, [nil, nil, nil, nil, nil, nil, 0])
        XCTAssertEqual(blocks[0].rows.last, [22, 23, 24, 25, 26, nil, nil])
        // Jan 1 2027 is a Friday; indices stay global.
        XCTAssertEqual(blocks[1].rows, [[nil, nil, nil, nil, nil, 27, 28]])
        let all = blocks.flatMap { $0.rows.flatMap { $0 } }.compactMap { $0 }
        XCTAssertEqual(all, Array(0..<29))
    }

    func testMonthBlocksKeepWeekdayAcrossMissingDay() {
        var dates = days(from: "2026-12-05", count: 5) // Sat 5 … Wed 9
        dates.remove(at: 2) // drop Mon 7
        let blocks = UILogicHistory.monthBlocks(dates: dates, calendar: CostaRica.calendar)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].rows[1], [1, nil, 2, 3, nil, nil, nil])
    }

    func testBarScaleIsFixedFromToken() {
        XCTAssertEqual(UILogicHistory.scaleTop, UILogicKjScale.historySparklineMax)
        let top = UILogicHistory.scaleTop
        XCTAssertEqual(UILogicHistory.barFraction(top / 2), 0.5, accuracy: 1e-9)
        XCTAssertEqual(UILogicHistory.barFraction(nil), 0)
        XCTAssertEqual(UILogicHistory.barFraction(.nan), 0)
        XCTAssertEqual(UILogicHistory.barFraction(-1), 0)
        // Above the top: clamps to full height, but the cell still prints the true value.
        XCTAssertEqual(UILogicHistory.barFraction(top + 39), 1)
        XCTAssertTrue(UILogicHistory.isClamped(top + 2))
        XCTAssertFalse(UILogicHistory.isClamped(top))
        XCTAssertFalse(UILogicHistory.isClamped(nil))
        XCTAssertEqual(UILogicHistory.cellValue(12.2), "12 kJ")
        XCTAssertEqual(UILogicHistory.barFraction(5, top: 0), 0)
    }

    func testSparklineCapShowsTrueValueOfHighestOffScalePoint() {
        XCTAssertNil(UILogicHistory.sparklineCap(values: [2, 6, nil, 9.9], top: 10))
        let cap = UILogicHistory.sparklineCap(values: [2, 12.2, nil, 49, 30], top: 10)
        XCTAssertEqual(cap?.index, 3)
        XCTAssertEqual(cap?.label, "▲ 49 kJ")
        XCTAssertEqual(UILogicHistory.sparklineTopTick, UILogicKjScale.historyTopTickLabel)
        XCTAssertEqual(UILogicHistory.sparklineTopTick,
                       "\(UILogicKjScale.number(UILogicKjScale.historySparklineMax)) kJ")
    }

    func testHighestLowestTiesGoToMostRecent() {
        let peaks: [Double?] = [4, 9, nil, 2, 9, 2, 5]
        XCTAssertEqual(UILogicHistory.highestIndex(peaks), 4)
        XCTAssertEqual(UILogicHistory.lowestIndex(peaks), 5)
        XCTAssertEqual(UILogicHistory.highestIndex(peaks, among: [0, 1, 2, 3]), 1)
        XCTAssertNil(UILogicHistory.highestIndex([nil, nil]))
        XCTAssertNil(UILogicHistory.lowestIndex([]))
    }

    func testQuickJumpsUsePastDaysOnly() {
        let ids = ["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02"]
        let peaks: [Double?] = [3.3, 6.5, 5.1, 40]
        let jumps = UILogicHistory.quickJumps(ids: ids, peaks: peaks, todayID: "2027-01-02")
        XCTAssertEqual(jumps, [
            UILogicHistory.Jump(kind: .highest, index: 1),
            UILogicHistory.Jump(kind: .lowest, index: 0),
            UILogicHistory.Jump(kind: .recent, index: 2),
            UILogicHistory.Jump(kind: .recent, index: 1),
        ])
        XCTAssertEqual(jumps.map { $0.kind.caption }, ["Highest day peak", "Lowest day peak", "Hindcast", "Hindcast"])
        XCTAssertEqual(UILogicHistory.quickJumps(ids: ["2027-01-02"], peaks: [4], todayID: "2027-01-02"), [])
        let noValues = UILogicHistory.quickJumps(ids: ["2027-01-01"], peaks: [nil], todayID: "2027-01-02")
        XCTAssertEqual(noValues, [UILogicHistory.Jump(kind: .recent, index: 0)])
    }

    func testNoJudgmentWords() {
        let words = [UILogicHistory.JumpKind.highest, .lowest, .recent].flatMap { [$0.caption, $0.spokenCaption] }
        for word in words {
            for banned in ["calm", "normal", "big", "Biggest", "Calmest"] {
                XCTAssertFalse(word.lowercased().contains(banned.lowercased()), word)
            }
        }
    }

    func testLastSlice() {
        XCTAssertEqual(UILogicHistory.lastSlice(count: 29), 0..<29)
        XCTAssertEqual(UILogicHistory.lastSlice(count: 45), 15..<45)
        XCTAssertEqual(UILogicHistory.lastSlice(count: 0), 0..<0)
        XCTAssertEqual(UILogicHistory.lastSlice(count: 5, length: 2), 3..<5)
    }

    func testSparklineStrings() {
        let peaks: [Double?] = Array(repeating: 6, count: 28) + [3.2, 11.6]
        XCTAssertEqual(UILogicHistory.sparklineSummary(peaks: peaks),
                       "Daily daylight peak wave energy, last 30 days, 3 to 12 kilojoules")
        let short: [Double?] = Array(repeating: 4, count: 27) + [2.1, 5.8]
        XCTAssertEqual(UILogicHistory.sparklineSummary(peaks: short),
                       "Daily daylight peak wave energy, last 29 days, 2 to 6 kilojoules")
        XCTAssertEqual(UILogicHistory.sparklineSummary(peaks: [nil]),
                       "Daily daylight peak wave energy, last 1 day, no values")
        XCTAssertEqual(UILogicHistory.sparklineSummary(peaks: [5.9, 6.1]),
                       "Daily daylight peak wave energy, last 2 days, 6 kilojoules")
        XCTAssertEqual(UILogicHistory.sparklineBottomTick, "0")
        XCTAssertEqual(UILogicHistory.sparklineTitle(dayCount: 29), "Day peak kJ · last 29 days")
    }

    func testCellStrings() {
        XCTAssertEqual(UILogicHistory.cellValue(10.6), "11 kJ")
        XCTAssertEqual(UILogicHistory.cellValue(nil), "—")
        XCTAssertEqual(
            UILogicHistory.cellLabel(daySpoken: "Thursday December 31", peak: 6.2,
                                     pinName: "Carrillo east end", hasNote: true, isToday: false),
            "Thursday December 31, day peak 6 kilojoules at Carrillo east end, has a field note"
        )
        XCTAssertEqual(
            UILogicHistory.cellLabel(daySpoken: "Saturday January 2", peak: nil,
                                     pinName: "Sámara town", hasNote: false, isToday: true),
            "Saturday January 2, today, no day peak value at Sámara town"
        )
        XCTAssertEqual(UILogicHistory.spokenWholeKj(1.2), "1 kilojoule")
    }

    func testJumpAndNoteStrings() {
        XCTAssertEqual(UILogicHistory.jumpLine(pillDate: "Thu 31 Dec", peak: 6.54), "Thu 31 Dec · 6.5 kJ")
        XCTAssertEqual(UILogicHistory.jumpLine(pillDate: "Thu 31 Dec", peak: nil), "Thu 31 Dec · —")
        XCTAssertEqual(
            UILogicHistory.jumpLabel(kind: .highest, daySpoken: "Thursday December 31",
                                     pinName: "Carrillo east end", peak: 6.5),
            "Highest day peak, Thursday December 31, Carrillo east end, 6.5 kilojoules"
        )
        XCTAssertEqual(UILogicHistory.noteMeta(pinShortName: "Car E", hour: 16), "Car E · 4:00p")
        XCTAssertEqual(UILogicHistory.noteLabel(pinName: "Carrillo east end", hour: 16, text: "Close break"),
                       "Field note, logged, Carrillo east end at 4 PM: Close break")
        XCTAssertEqual(UILogicHistory.notePrefix, "Note (logged):")
    }

    func testShownDayKeepsSelectionWhileTheDayStillExists() {
        let before = ["2027-01-02", "2027-01-03", "2026-12-31", "2027-01-01"]
        // After a reload or a saved note the same days come back: Jan 1 stays selected.
        XCTAssertEqual(UILogicHistory.shownDayID(selected: "2027-01-01", available: before,
                                                 today: "2027-01-02", fallback: "2027-01-02"), "2027-01-01")
        // A new set that still has the day, in another order: still kept.
        let reordered = ["2027-01-03", "2027-01-04", "2027-01-01", "2027-01-02"]
        XCTAssertEqual(UILogicHistory.shownDayID(selected: "2027-01-01", available: reordered,
                                                 today: "2027-01-02", fallback: "2027-01-03"), "2027-01-01")
        // A forecast day is kept the same way.
        XCTAssertEqual(UILogicHistory.shownDayID(selected: "2027-01-03", available: reordered,
                                                 today: "2027-01-02", fallback: "2027-01-03"), "2027-01-03")
    }

    func testShownDayFallsBackOnlyWhenTheDayIsGoneOrNothingIsSelected() {
        let days = ["2027-01-02", "2027-01-03"]
        XCTAssertEqual(UILogicHistory.shownDayID(selected: nil, available: days,
                                                 today: "2027-01-02", fallback: "2027-01-02"), "2027-01-02")
        XCTAssertEqual(UILogicHistory.shownDayID(selected: "2026-12-04", available: days,
                                                 today: "2027-01-02", fallback: "2027-01-02"), "2027-01-02")
        // Today missing from the file: the first forecast day.
        XCTAssertEqual(UILogicHistory.shownDayID(selected: "2026-12-04", available: ["2027-01-03"],
                                                 today: "2027-01-02", fallback: "2027-01-03"), "2027-01-03")
        XCTAssertNil(UILogicHistory.shownDayID(selected: "2027-01-01", available: [],
                                               today: "2027-01-02", fallback: nil))
    }
}
