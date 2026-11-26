import Foundation

public enum PointerMode: String, Sendable, Codable, CaseIterable {
    /// Like a trackpad: hand movement moves the pointer by a relative amount, with acceleration.
    case relative
    /// Like pointing: a box in the camera image maps straight onto the screen.
    case absolute
}

/// A rectangle in fractions of the camera image (0...1 on both axes, top-left origin).
public struct ZoneRect: Sendable, Codable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// Every threshold and tuning value used by the brain.
///
/// Distance units: "units" are fractions of the camera image height (see `HandFrame`).
/// "Hand scales" are multiples of the wrist-to-middle-knuckle distance, which makes
/// thresholds independent of how far the hand is from the camera.
public struct BrainSettings: Sendable, Codable, Equatable {
    // MARK: Pointer
    public var pointerMode: PointerMode = .absolute
    /// User-facing speed multiplier (relative mode).
    public var sensitivity: Double = 1.0
    /// Screen points per unit of hand movement when moving slowly (precise).
    public var minGain: Double = 900
    /// Screen points per unit when moving fast (crossing the screen).
    public var maxGain: Double = 3600
    /// Hand speed (units/s) at or below which `minGain` applies.
    public var accelLowSpeed: Double = 0.05
    /// Hand speed (units/s) at or above which `maxGain` applies.
    public var accelHighSpeed: Double = 0.8
    /// Part of the camera image that maps onto the screen in absolute mode (for the palm
    /// centre). Low enough that fingertips stay in view at the top of the screen, and about
    /// the screen's shape on a 16:9 camera.
    public var absoluteZone = ZoneRect(x: 0.25, y: 0.3, width: 0.5, height: 0.5)

    // MARK: Smoothing
    /// 0 = most responsive, 1 = smoothest.
    public var smoothing: Double = 0.5
    /// One-Euro beta: how quickly smoothing relaxes as the hand speeds up.
    public var filterBeta: Double = 4

    // MARK: Engage / disengage
    /// How long a hand (relaxed or open, not a fist or pinch) must be held still before the
    /// pointer follows it. After stopping with a fist, only an open palm starts again.
    public var engageHold: Double = 0.4
    /// "Still" while engaging: the palm may drift this far (hand scales). A hand just passing
    /// through the view doesn't start AirHalo.
    public var engageMaxDrift: Double = 0.5
    /// How long a fist must be held to stop. Long enough that a curled hand passing
    /// through a fist-like shape doesn't stop by accident.
    public var fistDisengageHold: Double = 0.8
    /// How long the hand can be missing before AirHalo disengages.
    public var lostHandTimeout: Double = 1.5
    /// Joints below this tracker confidence are treated as missing. Low: the back of the hand
    /// and turned hands get lower confidence but still track well enough.
    public var minJointConfidence: Double = 0.2

    // MARK: Pinch / click / drag
    /// Thumb-to-fingertip distance (hand scales) below which a pinch closes.
    public var pinchClose: Double = 0.25
    /// Distance above which a closed pinch opens again. Larger than `pinchClose` so it doesn't flicker.
    public var pinchOpen: Double = 0.40
    /// The pointer stays still for this long after a pinch closes, so clicks land where you aimed.
    public var clickFreeze: Double = 0.12
    /// Holding a pinch this long turns it into a drag.
    public var dragHoldTime: Double = 0.30
    /// Moving the hand this far (units) while pinched also starts a drag.
    public var dragDeadzone: Double = 0.02
    /// The thumb must stay on the middle fingertip this long for a right click, so the
    /// fingers brushing past each other (e.g. while forming the scroll pose) don't count.
    public var rightClickHold: Double = 0.1
    /// Max time between pinches for a double click. The app sets this from the system setting.
    public var doubleClickInterval: Double = 0.5
    /// Max pointer travel (points) between the clicks of a double click.
    public var doubleClickRadius: Double = 6

    // MARK: Finger poses
    /// Moves blur the camera image, so a pose can look wrong for a moment. Scrolling and
    /// swipes keep going through a lost pose this short.
    public var poseGrace: Double = 0.15
    /// A finger counts as extended (open palm) when wrist→tip is this many times wrist→knuckle.
    public var fingerExtended: Double = 1.5
    /// A finger counts as raised for the two- and three-finger poses above this ratio. Lower than
    /// `fingerExtended`: fingers bent or pointing toward the camera look shorter, and the ring
    /// finger bends a little when the little finger folds (they share a tendon).
    public var fingerRaised: Double = 1.3
    /// A finger counts as folded below this ratio.
    public var fingerFolded: Double = 1.3
    /// In the two- and three-finger poses, raised fingers must be at least this much longer
    /// (same ratio) than the folded ones, so a loosely curled hand isn't mistaken for them.
    public var fingerSeparation: Double = 0.3

    // MARK: Scroll
    public var scrollEnabled = true
    /// How long the two- or three-finger pose must be held before scrolling or swiping starts.
    public var scrollHold: Double = 0.2
    /// Points scrolled per unit the two raised fingertips move. They move when the hand moves
    /// up or down, and also when the fingers bend toward the camera and back.
    public var scrollGain: Double = 2500
    /// Content follows the hand, like natural scrolling on a trackpad.
    public var naturalScroll = true
    /// How long scrolling coasts after letting go (0 turns momentum off).
    public var scrollMomentum: Double = 0.35

    // MARK: Zoom
    public var zoomEnabled = true
    /// Fractional change in the distance between both hands that triggers one zoom step.
    public var zoomStep: Double = 0.18

    // MARK: Swipes (like three-finger and two-finger trackpad swipes)
    /// Three fingers moved sideways → switch Space.
    public var swipeEnabled = true
    /// Three fingers moved up → Mission Control, down → App Exposé.
    public var overviewSwipeEnabled = true
    /// Two fingers moved sideways → back / forward.
    public var pageSwipeEnabled = true
    /// A swipe fires once the hand has moved this far (hand scales), at any speed, mostly
    /// along one axis. One swipe per pose, like one swipe per touch on a trackpad.
    public var swipeMinTravel: Double = 1.0

    public init() {}

    /// One-Euro minimum cutoff derived from the smoothing slider.
    public var filterMinCutoff: Double {
        let s = min(max(smoothing, 0), 1)
        return 3.0 + (0.3 - 3.0) * s
    }
}
