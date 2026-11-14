import Foundation

/// Spots a flick: the palm travels far (in hand scales), fast, and mostly along one axis.
struct FlickDetector {
    enum Direction { case left, right, up, down }

    private var samples: [(time: Double, palm: Vec2, scale: Double)] = []

    mutating func reset() {
        samples.removeAll(keepingCapacity: true)
    }

    /// Adds this frame's palm and returns a direction once the recent movement is a flick
    /// of at least `minTravel` hand scales.
    mutating func add(_ m: HandMetrics, minTravel: Double, at t: Double, settings s: BrainSettings) -> Direction? {
        samples.append((t, m.palmCenter, m.scale))
        samples.removeAll { t - $0.time > s.swipeWindow }
        guard let first = samples.first, samples.count >= 3 else { return nil }

        let travel = (m.palmCenter - first.palm) / ((first.scale + m.scale) / 2)
        let (dx, dy) = (abs(travel.x), abs(travel.y))
        let distance = max(dx, dy)
        guard distance >= minTravel,
              distance / max(t - first.time, 1e-3) >= s.swipeMinSpeed,
              distance > 2 * min(dx, dy) else { return nil }
        if dx > dy { return travel.x < 0 ? .left : .right }
        return travel.y < 0 ? .up : .down
    }
}
