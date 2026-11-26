import AirHaloBrain
import CoreGraphics

/// Every hand gesture, in the order the tutorial teaches them.
enum Gesture: CaseIterable {
    case start, move, click, doubleClick, drag, rightClick, scroll, pageSwipe, zoom
    case switchSpace, missionControl, appExpose, stop

    var title: String {
        switch self {
        case .start: "Start"
        case .move: "Move the pointer"
        case .click: "Click"
        case .doubleClick: "Double click"
        case .drag: "Drag"
        case .rightClick: "Right click"
        case .scroll: "Scroll"
        case .pageSwipe: "Back and forward"
        case .zoom: "Zoom"
        case .switchSpace: "Switch desktop"
        case .missionControl: "Mission Control"
        case .appExpose: "App windows"
        case .stop: "Stop"
        }
    }

    var howTo: String {
        switch self {
        case .start: "Raise your hand in front of the camera, palm facing it, relaxed, and hold it still until the ring fills."
        case .move: "Move your hand around. Keep it relaxed: no need to open it wide. The dot follows it."
        case .click: "Touch your thumb and index finger together, then let go."
        case .doubleClick: "Pinch thumb and index finger twice, quickly."
        case .drag: "Pinch thumb and index finger, keep pinching while you move, then let go."
        case .rightClick: "Touch your thumb and middle finger together, then let go."
        case .scroll: "Raise your index and middle finger. Move your hand up or down, or bend the two fingers toward the camera and back."
        case .pageSwipe: "Raise index and middle finger, then move your hand sideways: right goes back, left goes forward. Slowly is fine."
        case .zoom: "Pinch with both hands, then pull them apart (zoom in) or together (zoom out)."
        case .switchSpace: "Raise three fingers (index, middle, ring). Tip: hold your little finger down with your thumb. Then move your hand left or right. Relax your hand to swipe again."
        case .missionControl: "Raise three fingers, palm facing the camera, and move your hand straight up to see all windows."
        case .appExpose: "Raise three fingers, palm facing the camera, and move your hand straight down to see this app's windows."
        case .stop: "Make a fist and hold it, or drop your hand out of view. Show an open palm to start again."
        }
    }

    /// The demo hands at `t` (0...1) through one loop of the animation. Built from the same
    /// hand shapes the gesture rules recognise, in a 4:3 box (x 0...1.33, y 0...1).
    func demoHands(at t: Double) -> [DemoHand] {
        let mid = Vec2(0.67, 0.62)
        func at(_ hand: DemoHand, _ dx: Double = 0, _ dy: Double = 0) -> [DemoHand] {
            [hand.with(center: mid + Vec2(dx, dy), size: 0.32)]
        }
        let open = DemoHand.openPalm(), relaxed = DemoHand.relaxed(), pinch = DemoHand.pinching(.index)
        let two = DemoHand.twoFinger(), three = DemoHand.threeFinger()
        let bent = DemoHand(fingers: [.relaxed, .relaxed, .folded, .folded])
        func during(_ ranges: ClosedRange<Double>...) -> Bool { ranges.contains { $0.contains(t) } }
        // Swipes: raise the fingers, move slowly, relax, and come back.
        let s = t < 0.8 ? Self.ease((t - 0.25) / 0.45) : 1 - Self.ease((t - 0.8) / 0.2)
        func swipe(_ pose: DemoHand) -> DemoHand { during(0.12...0.75) ? pose : relaxed }

        switch self {
        case .start: return at(relaxed)
        case .move: return at(relaxed, 0.25 * sin(2 * .pi * t), 0.08 * sin(4 * .pi * t))
        case .click: return at(during(0.4...0.55) ? pinch : open)
        case .doubleClick: return at(during(0.3...0.4, 0.5...0.6) ? pinch : open)
        case .drag:
            let x = 0.3 * Self.ease((t - 0.3) / 0.4) - 0.15
            return at(during(0.2...0.8) ? pinch : open, x)
        case .rightClick: return at(during(0.4...0.55) ? .pinching(.middle) : open)
        case .scroll:  // first the hand moves down and up, then only the fingers bend
            return t < 0.5 ? at(two, 0, 0.1 * sin(4 * .pi * t)) : at(during(0.6...0.7, 0.8...0.9) ? bent : two)
        case .pageSwipe: return at(swipe(two), 0.3 * s - 0.15)
        case .zoom:
            let gap = 0.3 + 0.07 * sin(2 * .pi * t)
            return [DemoHand.pinching(.index).with(center: mid + Vec2(gap, 0), size: 0.22),
                    DemoHand.pinching(.index).with(center: mid - Vec2(gap, 0), size: 0.22, isLeft: true)]
        case .switchSpace: return at(swipe(three), 0.15 - 0.3 * s)
        case .missionControl: return at(swipe(three), 0, 0.1 - 0.2 * s)
        case .appExpose: return at(swipe(three), 0, 0.2 * s - 0.1)
        case .stop: return at(t < 0.45 ? relaxed : .fist())
        }
    }

    private static func ease(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Steps for gestures turned off in Settings are left out of the tutorial.
    func isEnabled(in s: BrainSettings) -> Bool {
        switch self {
        case .scroll: s.scrollEnabled
        case .pageSwipe: s.scrollEnabled && s.pageSwipeEnabled
        case .zoom: s.zoomEnabled
        case .switchSpace: s.swipeEnabled
        case .missionControl, .appExpose: s.overviewSwipeEnabled
        default: true
        }
    }

    fileprivate func isDone(in t: Tutorial) -> Bool {
        let s = t.summary
        switch self {
        case .start: return t.halo.isEngaged
        case .move: return t.travel > 1.5
        case .click: return s.leftClicks > 0
        case .doubleClick: return s.doubleClicks > 0
        case .drag: return s.drags > 0
        case .rightClick: return s.rightClicks > 0
        case .scroll: return s.scrolls > 0
        case .pageSwipe: return s.count(.back, .forward) > 0
        case .zoom: return s.zooms > 0
        case .switchSpace: return s.spaceSwitches > 0
        case .missionControl: return s.count(.missionControl) > 0
        case .appExpose: return s.count(.appExpose) > 0
        case .stop: return t.wasEngaged && !t.halo.isEngaged
        }
    }
}

/// Tutorial progress. While it's open, gestures are only practised: nothing reaches the Mac.
struct Tutorial {
    let steps: [Gesture]
    private(set) var index = 0
    /// The current step's gesture was done.
    private(set) var isDone = false
    private(set) var halo = HaloState.hidden
    /// The last swipe or zoom seen, so you can tell what a movement was taken for.
    private(set) var lastAction: SystemAction?
    /// Where the practice dot is, each axis 0...1.
    private(set) var dot = CGPoint(x: 0.5, y: 0.5)
    fileprivate private(set) var summary = CommandSummary()
    fileprivate private(set) var travel: CGFloat = 0
    fileprivate private(set) var wasEngaged = false

    init(settings: BrainSettings) {
        steps = Gesture.allCases.filter { $0.isEnabled(in: settings) }
    }

    var gesture: Gesture? { steps.indices.contains(index) ? steps[index] : nil }
    var isFinished: Bool { index >= steps.count }

    mutating func record(_ output: EngineOutput) {
        halo = output.halo
        wasEngaged = wasEngaged || halo.isEngaged
        summary.add(output.commands)
        for command in output.commands {
            switch command {
            case let .action(action): lastAction = action
            case let .move(dx, dy): moveDot(to: CGPoint(x: dot.x + dx / 1200, y: dot.y + dy / 800))
            case let .moveTo(x, y): moveDot(to: CGPoint(x: x, y: y))
            default: break
            }
        }
        if !isDone, let gesture, gesture.isDone(in: self) { isDone = true }
    }

    /// Goes to a step and starts checking it afresh.
    mutating func go(to newIndex: Int) {
        index = min(max(newIndex, 0), steps.count)
        isDone = false
        summary = CommandSummary()
        lastAction = nil
        travel = 0
        wasEngaged = halo.isEngaged
    }

    private mutating func moveDot(to p: CGPoint) {
        let clamped = CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1))
        travel += hypot(clamped.x - dot.x, clamped.y - dot.y)
        dot = clamped
    }
}

extension SystemAction {
    var label: String {
        switch self {
        case .zoomIn: "Zoom in"
        case .zoomOut: "Zoom out"
        case .spaceLeft: "Desktop on the left"
        case .spaceRight: "Desktop on the right"
        case .missionControl: "Mission Control"
        case .appExpose: "App windows"
        case .back: "Back"
        case .forward: "Forward"
        }
    }
}
