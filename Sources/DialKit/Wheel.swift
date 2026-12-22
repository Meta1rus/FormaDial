import Foundation

/// Angles increase clockwise from twelve o'clock.
public enum Wheel {
    public static func offset(_ from: Int, _ to: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let delta = (to - from) % count
        if delta > count / 2 { return delta - count }
        if delta < -count / 2 { return delta + count }
        return delta
    }

    public static func index(turns: Double, startingAt current: Int, count: Int) -> Int {
        guard count > 0, turns.isFinite else { return 0 }
        let steps = Int((turns.truncatingRemainder(dividingBy: 1) * Double(count)).rounded())
        return (current + steps + count) % count
    }

    public static func angle(x: Double, y: Double) -> Double {
        atan2(x, -y) / (2 * .pi)
    }
}
