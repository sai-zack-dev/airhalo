import Foundation

public enum MouseButton: String, Sendable, Codable {
    case left, right
}

public enum ScrollPhase: String, Sendable, Codable {
    case began, changed, ended
    /// Coasting after the hand let go, like trackpad momentum.
    case momentum
    case momentumEnded
}

/// A trackpad gesture's system action. The platform layer decides how to trigger it
/// (on macOS: a keyboard shortcut).
public enum SystemAction: String, Sendable, Codable, CaseIterable {
    case zoomIn, zoomOut
    /// Swipe between Spaces and full-screen apps.
    case spaceLeft, spaceRight
    /// Swipe up: Mission Control. Swipe down: the current app's windows.
    case missionControl, appExpose
    /// Swipe between pages.
    case back, forward
}

/// What the brain asks the platform layer to do.
public enum Command: Sendable, Equatable {
    /// Move the pointer by this many screen points.
    case move(dx: Double, dy: Double)
    /// Move the pointer to a position on the desktop (all screens), each axis 0...1 from the top-left.
    case moveTo(x: Double, y: Double)
    case buttonDown(MouseButton, clickCount: Int)
    case buttonUp(MouseButton, clickCount: Int)
    /// Scroll content by this many points. Positive dy shows content further up the page
    /// (like a scroll wheel turned toward you), positive dx shows content further left.
    case scroll(dx: Double, dy: Double, phase: ScrollPhase)
    case action(SystemAction)
}

/// What the halo cursor should look like.
public struct HaloState: Sendable, Equatable {
    public enum Mode: String, Sendable {
        case hidden
        /// Stopped with a fist: an open palm starts again.
        case stopped
        /// Open palm seen, waiting for the engage hold to finish.
        case arming
        case hover
        case pressed
        case dragging
        case rightPressed
        case scrolling
        /// Three fingers raised, waiting for the hand to move.
        case swiping
        case zooming
    }

    public var mode: Mode
    /// 0 = fingers apart, 1 = pinch closed. Drives the ring shrinking.
    public var pinchProgress: Double
    /// 0...1 while arming.
    public var armingProgress: Double

    public init(mode: Mode = .hidden, pinchProgress: Double = 0, armingProgress: Double = 0) {
        self.mode = mode
        self.pinchProgress = pinchProgress
        self.armingProgress = armingProgress
    }

    public static let hidden = HaloState()
}

public struct EngineOutput: Sendable, Equatable {
    public var commands: [Command]
    public var halo: HaloState

    public init(commands: [Command] = [], halo: HaloState = .hidden) {
        self.commands = commands
        self.halo = halo
    }
}
