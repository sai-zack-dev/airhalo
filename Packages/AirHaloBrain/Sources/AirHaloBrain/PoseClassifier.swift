import Foundation

/// The hand shapes the gesture engine cares about, for one frame.
public struct Pose: Sendable, Equatable {
    /// All four fingers straight.
    public var openPalm = false
    /// All four fingers curled.
    public var fist = false
    /// Index and middle raised, ring and little folded (the scroll pose).
    public var twoFinger = false
    /// Index, middle and ring raised, little folded (the swipe pose).
    public var threeFinger = false
    /// Looser shapes that keep a scroll / swipe going once started: the raised fingers may
    /// bend (toward the camera) as long as they stay clearly above the folded ones.
    public var keepsTwoFinger = false
    public var keepsThreeFinger = false
    /// Thumb touching index tip.
    public var indexPinched = false
    /// Thumb touching middle tip (right click).
    public var middlePinched = false

    public init() {}
}

/// Turns hand metrics into a `Pose`. Keeps pinch state between frames so a pinch
/// needs to open clearly (`pinchOpen`) before it counts as released (hysteresis).
public struct PoseClassifier: Sendable {
    private var indexPinched = false
    private var middlePinched = false
    private var pinchesBlocked = false

    public init() {}

    public mutating func reset() {
        indexPinched = false
        middlePinched = false
        pinchesBlocked = false
    }

    /// No pinch can close until the thumb is clearly away from both fingertips. Used while
    /// scrolling or swiping: bent fingers brush the thumb, which isn't a click.
    public mutating func blockPinches() {
        pinchesBlocked = true
        indexPinched = false
        middlePinched = false
    }

    public mutating func classify(_ m: HandMetrics, settings s: BrainSettings) -> Pose {
        if pinchesBlocked, m.indexPinch > s.pinchOpen, m.middlePinch > s.pinchOpen { pinchesBlocked = false }

        // Index pinch wins over middle pinch when the thumb is near both.
        if indexPinched {
            if m.indexPinch > s.pinchOpen { indexPinched = false }
        } else if m.indexPinch < s.pinchClose, !middlePinched, !pinchesBlocked {
            indexPinched = true
        }

        if middlePinched {
            if m.middlePinch > s.pinchOpen { middlePinched = false }
        } else if !indexPinched, !pinchesBlocked, !Self.scrollShape(m, s),
                  m.middlePinch < s.pinchClose, m.indexPinch > s.pinchClose * 1.5 {
            middlePinched = true
        }

        var pose = Pose()
        pose.indexPinched = indexPinched
        pose.middlePinched = middlePinched

        let anyPinch = indexPinched || middlePinched
        pose.openPalm = !anyPinch && Finger.allCases.allSatisfy { m.isExtended($0, settings: s) }
        pose.fist = !anyPinch && Finger.allCases.allSatisfy { m.isFolded($0, settings: s) }
        pose.twoFinger = !anyPinch && Self.only([.index, .middle], raisedIn: m, settings: s)
        pose.threeFinger = !anyPinch && Self.only([.index, .middle, .ring], raisedIn: m, settings: s)
        pose.keepsTwoFinger = Self.only([.index, .middle], raisedIn: m, settings: s, loose: true)
        pose.keepsThreeFinger = Self.only([.index, .middle, .ring], raisedIn: m, settings: s, loose: true)
        return pose
    }

    /// Ring and little folded (or tucked out of sight): the scroll shape. The thumb touching the
    /// middle tip is then the scroll fingers bending, not a right click (done with them relaxed).
    static func scrollShape(_ m: HandMetrics, _ s: BrainSettings) -> Bool {
        [Finger.ring, .little].allSatisfy { (m.fingerExtension[$0.rawValue] ?? 0) < s.fingerFolded }
    }

    /// Exactly these fingers are raised and the others folded, with a clear gap between them.
    /// Loose: the raised fingers may be bent, and a smaller gap is enough.
    static func only(_ up: [Finger], raisedIn m: HandMetrics, settings s: BrainSettings, loose: Bool = false) -> Bool {
        let down = Finger.allCases.filter { !up.contains($0) }
        let upRatios = up.compactMap { m.fingerExtension[$0.rawValue] }
        // A folded finger's tip is often tucked behind the palm or thumb, out of sight.
        let longestDown = down.map { m.fingerExtension[$0.rawValue] ?? 0 }.max() ?? 0
        guard upRatios.count == up.count, let shortestUp = upRatios.min(), longestDown < s.fingerFolded else { return false }
        let gap = shortestUp - longestDown
        return loose ? gap >= s.fingerSeparation / 2 : shortestUp > s.fingerRaised && gap >= s.fingerSeparation
    }
}
