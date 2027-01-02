import XCTest
@testable import SamaraCore

final class UILogicWeekGestureTests: XCTestCase {
    typealias G = UILogicWeekGesture

    // MARK: State machine

    func testThresholdConstants() {
        XCTAssertEqual(G.tapMaxTranslation, 10)
        XCTAssertEqual(G.tapMaxDuration, 0.25)
        XCTAssertEqual(G.lockDistance, 10)
        XCTAssertEqual(G.axisRatio, 1.2)
    }

    func testBeganIsPendingAndDoesNothing() {
        var state = G.State()
        XCTAssertEqual(state.phase, .idle)
        XCTAssertEqual(state.began(x: 100, y: 20, t: 0), .none)
        XCTAssertEqual(state.phase, .pending)
        XCTAssertTrue(state.isTracking(startX: 100, startY: 20))
        XCTAssertFalse(state.isTracking(startX: 140, startY: 20))
    }

    func testQuickShortTouchIsTap() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 10)
        XCTAssertEqual(state.moved(x: 103, y: 22, t: 10.05), .none)
        XCTAssertEqual(state.ended(x: 104, y: 22, t: 10.2), .tap(x: 100))
        XCTAssertEqual(state.phase, .idle)
    }

    func testTapWithoutAnyMove() {
        var state = G.State()
        _ = state.began(x: 30, y: 5, t: 0)
        XCTAssertEqual(state.ended(x: 30, y: 5, t: 0.1), .tap(x: 30))
    }

    func testLongPressIsNeitherTapNorScrub() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        XCTAssertEqual(state.moved(x: 102, y: 20, t: 0.3), .none)
        XCTAssertEqual(state.ended(x: 102, y: 20, t: 0.3), .none)
    }

    func testDurationExactlyAtLimitIsNoTap() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        XCTAssertEqual(state.ended(x: 100, y: 20, t: 0.25), .none)
    }

    func testTranslationAtTenIsNoTap() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        // 6-8-10 triangle: exactly 10 pt total, not horizontal enough to lock.
        XCTAssertEqual(state.ended(x: 106, y: 28, t: 0.1), .none)
    }

    func testHorizontalDragLocksScrub() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        XCTAssertEqual(state.moved(x: 105, y: 20, t: 0.02), .none)
        XCTAssertEqual(state.moved(x: 110, y: 22, t: 0.04), .scrub(x: 110))
        XCTAssertEqual(state.phase, .scrubbing)
    }

    func testHorizontalNeedsRatio() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        // dx 12, dy 10: 12 > 12 is false, so no lock.
        XCTAssertEqual(state.moved(x: 112, y: 30, t: 0.05), .none)
        XCTAssertEqual(state.phase, .pending)
    }

    func testScrubStaysLockedWhenFingerMovesVertically() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        _ = state.moved(x: 120, y: 20, t: 0.05)
        XCTAssertEqual(state.moved(x: 121, y: 120, t: 0.2), .scrub(x: 121))
        XCTAssertEqual(state.phase, .scrubbing)
        XCTAssertEqual(state.ended(x: 125, y: 130, t: 0.5), .scrub(x: 125))
        XCTAssertEqual(state.phase, .idle)
    }

    func testVerticalDragYields() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        XCTAssertEqual(state.moved(x: 101, y: 32, t: 0.05), .yieldToScroll)
        XCTAssertEqual(state.phase, .yielded)
        // Never scrubs afterwards, even when the finger goes sideways.
        XCTAssertEqual(state.moved(x: 200, y: 33, t: 0.1), .none)
        XCTAssertEqual(state.ended(x: 200, y: 33, t: 0.2), .none)
    }

    func testVerticalJitterDoesNotYield() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        XCTAssertEqual(state.moved(x: 100, y: 24, t: 0.03), .none)
        XCTAssertEqual(state.phase, .pending)
        XCTAssertEqual(state.ended(x: 100, y: 24, t: 0.1), .tap(x: 100))
    }

    func testDiagonalStaysPendingThenEndsAsNothing() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        XCTAssertEqual(state.moved(x: 115, y: 35, t: 0.05), .none)
        XCTAssertEqual(state.ended(x: 115, y: 35, t: 0.1), .none)
    }

    func testFlickEndingBeforeAnyMoveScrubs() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        XCTAssertEqual(state.ended(x: 140, y: 22, t: 0.08), .scrub(x: 140))
    }

    func testMoveWithoutBeganStartsATouch() {
        var state = G.State()
        XCTAssertEqual(state.moved(x: 50, y: 5, t: 1), .none)
        XCTAssertEqual(state.phase, .pending)
    }

    func testEndedWhenIdleIsNone() {
        var state = G.State()
        XCTAssertEqual(state.ended(x: 50, y: 5, t: 1), .none)
    }

    func testCancelResets() {
        var state = G.State()
        _ = state.began(x: 100, y: 20, t: 0)
        _ = state.moved(x: 130, y: 20, t: 0.1)
        state.cancel()
        XCTAssertEqual(state, G.State())
    }

    // MARK: Hours and x

    func testClockHourAndClamp() {
        XCTAssertEqual(G.clockHour(atX: 100, plotLeft: 100, plotRight: 340), 0)
        XCTAssertEqual(G.clockHour(atX: 265, plotLeft: 100, plotRight: 340), 16)
        XCTAssertEqual(G.clockHour(atX: 340, plotLeft: 100, plotRight: 340), 23)
        XCTAssertEqual(G.clockHour(atX: 10, plotLeft: 100, plotRight: 340), 0)
        XCTAssertEqual(G.clockHour(atX: 500, plotLeft: 100, plotRight: 340), 23)
        XCTAssertEqual(G.clockHour(atX: 5, plotLeft: 10, plotRight: 10), 0)
    }

    func testSnap() {
        XCTAssertEqual(G.snap(hour: 16, step: 3), 15)
        XCTAssertEqual(G.snap(hour: 23, step: 3), 21)
        XCTAssertEqual(G.snap(hour: 16, step: 1), 16)
        XCTAssertEqual(G.snap(hour: -4, step: 3), 0)
        XCTAssertEqual(G.snap(hour: 30, step: 1), 23)
        XCTAssertEqual(G.snap(hour: 7, step: 0), 7)
    }

    func testScrubHour() {
        XCTAssertEqual(G.scrubHour(atX: 265, plotLeft: 100, plotRight: 340, step: 3), 15)
        XCTAssertEqual(G.scrubHour(atX: 265, plotLeft: 100, plotRight: 340, step: 1), 16)
    }

    func testHairlineAtBlockCenter() {
        // 240 pt plot: 10 pt per hour. Block 15–18 center = 16.5 h.
        XCTAssertEqual(G.hairlineX(hour: 16, step: 3, plotLeft: 100, plotRight: 340), 265, accuracy: 0.001)
        XCTAssertEqual(G.hairlineX(hour: 16, step: 1, plotLeft: 100, plotRight: 340), 265, accuracy: 0.001)
        XCTAssertEqual(G.hairlineX(hour: 0, step: 3, plotLeft: 100, plotRight: 340), 115, accuracy: 0.001)
        XCTAssertEqual(G.hairlineX(hour: 23, step: 1, plotLeft: 100, plotRight: 340), 335, accuracy: 0.001)
    }

    func testTapHour() {
        XCTAssertNil(G.tapHour(atX: 20, labelColumnWidth: 50, plotLeft: 89, plotRight: 329))
        XCTAssertEqual(G.tapHour(atX: 60, labelColumnWidth: 50, plotLeft: 89, plotRight: 329), 0)
        XCTAssertEqual(G.tapHour(atX: 259, labelColumnWidth: 50, plotLeft: 89, plotRight: 329), 17)
    }

    func testStepped() {
        XCTAssertEqual(G.stepped(nil, step: 3, up: true), 12)
        XCTAssertEqual(G.stepped(nil, step: 1, up: false), 12)
        XCTAssertEqual(G.stepped(15, step: 3, up: true), 18)
        XCTAssertEqual(G.stepped(21, step: 3, up: true), 21)
        XCTAssertEqual(G.stepped(0, step: 3, up: false), 0)
        XCTAssertEqual(G.stepped(16, step: 3, up: false), 12)
        XCTAssertEqual(G.stepped(23, step: 1, up: true), 23)
        XCTAssertEqual(G.stepped(5, step: 1, up: false), 4)
    }
}
