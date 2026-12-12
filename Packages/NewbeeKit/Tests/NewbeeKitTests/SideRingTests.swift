import Foundation
import Testing
@testable import NewbeeKit

@Suite("Breastfeeding ring sides")
struct SideRingTests {
    /// Screen positions as turns clockwise from 12 o'clock.
    private let threeOClock = 0.25
    private let nineOClock = 0.75

    @Test func evenSplitPutsLeftOnTheLeft() {
        #expect(SideRing.rotationDegrees(leftShare: 0.5) == 0)
        #expect(SideRing.side(atTurn: nineOClock, leftShare: 0.5) == .left)
        #expect(SideRing.side(atTurn: threeOClock, leftShare: 0.5) == .right)
    }

    @Test(arguments: [0.05, 0.2, 0.35, 0.5, 0.65, 0.8, 0.95])
    func leftIsCenteredOnNineAndRightOnThreeForAnySplit(leftShare: Double) {
        #expect(SideRing.side(atTurn: nineOClock, leftShare: leftShare) == .left)
        #expect(SideRing.side(atTurn: threeOClock, leftShare: leftShare) == .right)
        // Right is drawn first from 12 o'clock; after the turn its middle sits at 3 o'clock.
        let rightMiddle = (1 - leftShare) / 2 + SideRing.rotationDegrees(leftShare: leftShare) / 360
        #expect(abs(rightMiddle - threeOClock) < 0.000_1)
    }

    @Test func mostlyLeftWrapsLeftOverTheTopAndBottom() {
        // 80% Left: 12 and 6 o'clock are Left, only around 3 o'clock is Right.
        #expect(SideRing.side(atTurn: 0, leftShare: 0.8) == .left)
        #expect(SideRing.side(atTurn: 0.5, leftShare: 0.8) == .left)
        #expect(SideRing.side(atTurn: 0.3, leftShare: 0.8) == .right)
    }

    @Test func turnRunsClockwiseFromTwelve() {
        #expect(abs(SideRing.turn(dx: 0, dy: -1) - 0) < 0.000_1)
        #expect(abs(SideRing.turn(dx: 1, dy: 0) - 0.25) < 0.000_1)
        #expect(abs(SideRing.turn(dx: 0, dy: 1) - 0.5) < 0.000_1)
        #expect(abs(SideRing.turn(dx: -1, dy: 0) - 0.75) < 0.000_1)
        #expect(SideRing.side(atTurn: 0.5, leftShare: nil) == nil)
    }
}
