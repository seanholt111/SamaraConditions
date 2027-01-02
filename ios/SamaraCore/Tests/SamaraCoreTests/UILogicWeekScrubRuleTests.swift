import XCTest
@testable import SamaraCore

final class UILogicWeekScrubRuleTests: XCTestCase {
    typealias R = UILogicWeekScrubRule

    func testDragSetsAndReleaseKeeps() {
        var gate = R.Gate()
        let token = gate.token
        XCTAssertEqual(gate.apply(.touchScrub(token: token)), .set)
        XCTAssertEqual(gate.apply(.touchScrub(token: token)), .set)
        XCTAssertEqual(gate.apply(.release), .keep, "the scrub persists after release")
        XCTAssertEqual(gate.token, token, "release does not start a new generation")
    }

    func testEveryClearEventClears() {
        for event in [R.Event.tabChanged, .emptyTap, .openDay] {
            var gate = R.Gate()
            XCTAssertEqual(gate.apply(event), .clear, "\(event)")
        }
    }

    /// The flaky-test ordering: drag on Waves, tab switch to Heat, then a late end event from the
    /// Waves row that started before the switch.
    func testLateGestureEventAfterTabSwitchCannotResurrectScrub() {
        var gate = R.Gate()
        let wavesTouch = gate.token
        XCTAssertEqual(gate.apply(.touchScrub(token: wavesTouch)), .set)
        XCTAssertEqual(gate.apply(.tabChanged), .clear)
        XCTAssertEqual(gate.apply(.touchScrub(token: wavesTouch)), .ignore, "late onEnded after the tab switch")
        XCTAssertEqual(gate.apply(.touchScrub(token: wavesTouch)), .ignore, "late onChanged after the tab switch")
        XCTAssertEqual(gate.apply(.release), .keep)
    }

    func testLateEventAfterEmptyTapOrOpenDayIsIgnored() {
        for clear in [R.Event.emptyTap, .openDay] {
            var gate = R.Gate()
            let touch = gate.token
            _ = gate.apply(.touchScrub(token: touch))
            XCTAssertEqual(gate.apply(clear), .clear)
            XCTAssertEqual(gate.apply(.touchScrub(token: touch)), .ignore, "\(clear)")
        }
    }

    func testNewTouchAfterClearScrubsAgain() {
        var gate = R.Gate()
        let first = gate.token
        _ = gate.apply(.touchScrub(token: first))
        _ = gate.apply(.tabChanged)
        let second = gate.token
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(gate.apply(.touchScrub(token: second)), .set, "a touch that began on the new tab scrubs")
    }

    func testTokenFromTwoClearsAgoStaysStale() {
        var gate = R.Gate()
        let old = gate.token
        _ = gate.apply(.tabChanged)
        _ = gate.apply(.emptyTap)
        XCTAssertEqual(gate.apply(.touchScrub(token: old)), .ignore)
        XCTAssertEqual(gate.apply(.touchScrub(token: old + 1)), .ignore)
        XCTAssertEqual(gate.apply(.touchScrub(token: gate.token)), .set)
    }

    func testVoiceOverAdjustAlwaysSets() {
        var gate = R.Gate()
        _ = gate.apply(.tabChanged)
        XCTAssertEqual(gate.apply(.adjust), .set)
    }
}
