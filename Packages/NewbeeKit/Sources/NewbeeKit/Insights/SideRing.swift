import Foundation

/// Geometry for the Insights Breastfeeding ring, so Left always sits on the left.
///
/// Swift Charts draws a ring's sectors clockwise from 12 o'clock in the order given. The ring
/// draws Right first and is then turned by `rotationDegrees`, which centers Right on 3 o'clock and
/// Left on 9 o'clock whatever the split.
public enum SideRing {
    /// Clockwise turn, in degrees, to apply to a ring drawn Right first. `leftShare` is Left's
    /// part of the time, 0...1; `nil` (no time yet) is treated as an even split.
    public static func rotationDegrees(leftShare: Double?) -> Double {
        let rightShare = 1 - min(max(leftShare ?? 0.5, 0), 1)
        return 90 - rightShare * 180
    }

    /// The side under a touch on the turned ring. `turn` is the touch's position clockwise from
    /// 12 o'clock as seen on screen, 0..<1. `nil` with no time yet.
    public static func side(atTurn turn: Double, leftShare: Double?) -> Side? {
        guard let leftShare else { return nil }
        let rightShare = 1 - min(max(leftShare, 0), 1)
        // Undo the rotation to get back to where Swift Charts drew it.
        var drawn = (turn - rotationDegrees(leftShare: leftShare) / 360).truncatingRemainder(dividingBy: 1)
        if drawn < 0 { drawn += 1 }
        return drawn < rightShare ? .right : .left
    }

    /// Clockwise from 12 o'clock, 0..<1, for a point relative to the ring's center (y down).
    public static func turn(dx: Double, dy: Double) -> Double {
        let turn = atan2(dx, -dy) / (2 * .pi)
        return turn < 0 ? turn + 1 : turn
    }
}
