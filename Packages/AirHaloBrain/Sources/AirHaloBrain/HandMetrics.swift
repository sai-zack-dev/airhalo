import Foundation

/// Measurements of one hand that the gesture rules are written in terms of.
public struct HandMetrics: Sendable, Equatable {
    /// Wrist to middle-finger knuckle, in units. Used to make every threshold distance-independent.
    public var scale: Double
    /// Average of the wrist and the four knuckles. It barely moves when you pinch,
    /// which is why the pointer follows it instead of a fingertip.
    public var palmCenter: Vec2
    /// Thumb tip to index tip, in hand scales. Infinite (not pinching) when a tip is hidden.
    public var indexPinch: Double
    /// Thumb tip to middle tip, in hand scales. Infinite when a tip is hidden.
    public var middlePinch: Double
    /// Midpoint of the thumb and index tips (where a pinch "is"); the palm when hidden.
    public var pinchPoint: Vec2
    /// Midpoint of the index and middle tips: what scrolling follows; the palm when hidden.
    public var twoFingerTip: Vec2
    /// For each finger (index, middle, ring, little): wrist→tip divided by wrist→knuckle.
    /// About 1.9 when straight, about 0.9 when curled. Nil when the tip is hidden (e.g. the
    /// back of the hand faces the camera): then the finger counts as neither raised nor folded.
    public var fingerExtension: [Double?]

    /// Needs only the wrist and knuckles, so the hand stays tracked when fingertips are hidden.
    public init?(hand: Hand, minConfidence: Double = 0.2) {
        let palmJoints: [Joint] = [.wrist, .indexMCP, .middleMCP, .ringMCP, .littleMCP]
        guard palmJoints.allSatisfy({ hand.confidence($0) >= minConfidence }) else { return nil }
        func visible(_ joint: Joint) -> Vec2? { hand.confidence(joint) >= minConfidence ? hand[joint] : nil }

        let wrist = hand[.wrist]
        let scale = wrist.distance(to: hand[.middleMCP])
        guard scale > 0.02 else { return nil }
        self.scale = scale

        let palm = palmJoints.reduce(Vec2.zero) { $0 + hand[$1] } / Double(palmJoints.count)
        palmCenter = palm

        let (thumb, index, middle) = (visible(.thumbTip), visible(.indexTip), visible(.middleTip))
        func between(_ a: Vec2?, _ b: Vec2?) -> (distance: Double, mid: Vec2)? {
            guard let a, let b else { return nil }
            return (a.distance(to: b) / scale, (a + b) / 2)
        }
        indexPinch = between(thumb, index)?.distance ?? .infinity
        middlePinch = between(thumb, middle)?.distance ?? .infinity
        pinchPoint = between(thumb, index)?.mid ?? palm
        twoFingerTip = between(index, middle)?.mid ?? palm

        fingerExtension = Finger.allCases.map { finger in
            let knuckle = wrist.distance(to: hand[finger.mcp])
            guard knuckle > 1e-6, let tip = visible(finger.tip) else { return nil }
            return wrist.distance(to: tip) / knuckle
        }
    }

    public func isExtended(_ finger: Finger, settings: BrainSettings) -> Bool {
        fingerExtension[finger.rawValue].map { $0 > settings.fingerExtended } ?? false
    }

    public func isFolded(_ finger: Finger, settings: BrainSettings) -> Bool {
        fingerExtension[finger.rawValue].map { $0 < settings.fingerFolded } ?? false
    }
}
