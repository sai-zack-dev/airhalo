import Foundation

/// A deliberate swipe: since the pose started, the hand has travelled far enough (in hand
/// scales), mostly along one axis. Speed doesn't matter, so slow, natural moves work.
struct SwipeTracker {
    enum Direction { case left, right, up, down }

    private var start: Vec2?

    /// Starts measuring from the next point.
    mutating func reset() {
        start = nil
    }

    mutating func direction(at point: Vec2, scale: Double, minTravel: Double) -> Direction? {
        let origin = start ?? point
        start = origin
        let travel = (point - origin) / scale
        let (dx, dy) = (abs(travel.x), abs(travel.y))
        guard max(dx, dy) >= minTravel, max(dx, dy) > 2 * min(dx, dy) else { return nil }
        if dx > dy { return travel.x < 0 ? .left : .right }
        return travel.y < 0 ? .up : .down
    }
}
