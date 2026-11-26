import Foundation

/// Builds simple, upright hands in each pose the brain recognises: for tests, and for
/// the tutorial's animated demos (so they show exactly the shapes that work).
public struct DemoHand: Sendable {
    public enum Pinch: Sendable { case none, index, middle }
    public enum FingerShape: Sendable { case extended, relaxed, folded }

    public var center = Vec2(0.9, 0.5)
    /// Roughly the wrist-to-knuckle distance, in units.
    public var size = 0.2
    public var fingers: [FingerShape] = [.extended, .extended, .extended, .extended]
    public var pinch: Pinch = .none
    /// A left hand: the thumb is on the other side.
    public var isLeft = false

    public init(center: Vec2 = Vec2(0.9, 0.5), fingers: [FingerShape] = [.extended, .extended, .extended, .extended],
                pinch: Pinch = .none) {
        self.center = center
        self.fingers = fingers
        self.pinch = pinch
    }

    public static func openPalm(at center: Vec2 = Vec2(0.9, 0.5)) -> DemoHand {
        DemoHand(center: center)
    }

    public static func fist(at center: Vec2 = Vec2(0.9, 0.5)) -> DemoHand {
        DemoHand(center: center, fingers: [.folded, .folded, .folded, .folded])
    }

    public static func relaxed(at center: Vec2 = Vec2(0.9, 0.5)) -> DemoHand {
        DemoHand(center: center, fingers: [.relaxed, .relaxed, .relaxed, .relaxed])
    }

    public static func twoFinger(at center: Vec2 = Vec2(0.9, 0.5)) -> DemoHand {
        DemoHand(center: center, fingers: [.extended, .extended, .folded, .folded])
    }

    public static func threeFinger(at center: Vec2 = Vec2(0.9, 0.5)) -> DemoHand {
        DemoHand(center: center, fingers: [.extended, .extended, .extended, .folded])
    }

        public static func pinching(_ kind: Pinch = .index, at center: Vec2 = Vec2(0.9, 0.5)) -> DemoHand {
        DemoHand(center: center, pinch: kind)
    }

    /// The same pose somewhere else, at another size, or as a left hand.
    public func with(center: Vec2? = nil, size: Double? = nil, isLeft: Bool? = nil) -> DemoHand {
        var copy = self
        copy.center = center ?? self.center
        copy.size = size ?? self.size
        copy.isLeft = isLeft ?? self.isLeft
        return copy
    }

    public func make() -> Hand {
        let s = size
        let c = center
        let side: Double = isLeft ? -1 : 1
        func p(_ dx: Double, _ dy: Double) -> Vec2 { Vec2(c.x + side * dx * s, c.y + dy * s) }

        var points = [Vec2](repeating: .zero, count: Joint.count)
        points[Joint.wrist.rawValue] = p(0, 0.5)

        let knuckleX: [Double] = [-0.36, -0.12, 0.12, 0.36]
        for finger in Finger.allCases {
            let kx = knuckleX[finger.rawValue]
            let base = finger.mcp.rawValue
            points[base] = p(kx, -0.5)
            let shape = fingers[finger.rawValue]
            switch shape {
            case .extended:
                points[base + 1] = p(kx, -0.9)
                points[base + 2] = p(kx, -1.15)
                points[base + 3] = p(kx, -1.35)
            case .relaxed:
                points[base + 1] = p(kx, -0.8)
                points[base + 2] = p(kx, -0.9)
                points[base + 3] = p(kx, -0.95)
            case .folded:
                points[base + 1] = p(kx, -0.75)
                points[base + 2] = p(kx, -0.6)
                points[base + 3] = p(kx, -0.3)
            }
        }

        // Thumb, resting off to the side.
        points[Joint.thumbCMC.rawValue] = p(-0.3, 0.3)
        points[Joint.thumbMCP.rawValue] = p(-0.55, 0.05)
        points[Joint.thumbIP.rawValue] = p(-0.7, -0.15)
        points[Joint.thumbTip.rawValue] = p(-0.8, -0.35)

        switch pinch {
        case .none:
            break
        case .index:
            points[Joint.indexPIP.rawValue] = p(-0.45, -0.85)
            points[Joint.indexDIP.rawValue] = p(-0.55, -0.75)
            points[Joint.indexTip.rawValue] = p(-0.6, -0.6)
            points[Joint.thumbTip.rawValue] = p(-0.57, -0.58)
        case .middle:
            points[Joint.middlePIP.rawValue] = p(-0.2, -0.85)
            points[Joint.middleDIP.rawValue] = p(-0.35, -0.75)
            points[Joint.middleTip.rawValue] = p(-0.4, -0.65)
            points[Joint.thumbTip.rawValue] = p(-0.37, -0.63)
        }

        return Hand(chirality: isLeft ? .left : .right, points: points.map { HandPoint($0) })
    }
}
