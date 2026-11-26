import Foundation

/// The gesture state machine: hand frames in, pointer commands and halo state out.
///
/// Not thread-safe: feed it from one queue. Platform-independent: all it needs is
/// `HandFrame`s in the coordinate convention documented there.
public final class GestureEngine {
    public var settings: BrainSettings {
        didSet {
            filter.configure(minCutoff: settings.filterMinCutoff, beta: settings.filterBeta)
            tipFilter.configure(minCutoff: settings.filterMinCutoff, beta: settings.filterBeta)
        }
    }

    enum Mode: Equatable {
        case idle
        case hover
        case pressing        // left button down, not yet a drag
        case dragging
        case rightPressing
        case scrolling       // two fingers raised
        case swiping         // three fingers raised
        case zooming
    }

    private(set) var mode: Mode = .idle

    private var filter: OneEuroFilter2D
    /// Smooths the two raised fingertips while scrolling.
    private var tipFilter: OneEuroFilter2D
    private var primaryClassifier = PoseClassifier()
    private var secondaryClassifier = PoseClassifier()

    // Hand identity
    private var lastPrimaryPalm: Vec2?
    private var lastHandSeen: Double?

    // Movement
    private var lastFilteredPalm: Vec2?
    private var lastTime: Double?
    private var freezeUntil: Double = 0
    /// Last pointing-mode position sent, so a still hand doesn't resend it every frame.
    private var lastPointerTarget: Vec2?

    // Engage / disengage
    private var arming: (since: Double, palm: Vec2)?
    /// After stopping with a fist, only an open palm starts again (until the hand leaves view).
    private var needsOpenPalm = false
    private var fistSince: Double?

    // Two- and three-finger poses
    /// The pose being held before scrolling / swiping starts, and since when.
    private var gesturePose: (threeFinger: Bool, since: Double)?
    /// When the scroll / swipe pose went missing (it may come back after a blurry frame).
    private var poseLostSince: Double?
    private var swipe = SwipeTracker()
    /// One swipe per pose, like one swipe per touch on a trackpad.
    private var swipeDone = false

    // Click / drag
    private var pressStartTime: Double = 0
    private var pressStartPalm: Vec2 = .zero
    private var pressClickCount = 1
    /// The right button goes down only after the pinch is held `rightClickHold`.
    private var rightDown = false
    private var lastClickDownTime: Double?
    private var lastClickCount = 0
    private var travelSinceClick: Double = 0

    // Scroll
    private var scrollStarted = false
    private var lastTip: Vec2?
    private var scrollVelocity: Vec2 = .zero
    private var momentumUntil: Double?
    private var momentumTime: Double = 0

    // Zoom
    private var zoomAnchor: Double?

    public init(settings: BrainSettings = BrainSettings()) {
        self.settings = settings
        filter = OneEuroFilter2D(minCutoff: settings.filterMinCutoff, beta: settings.filterBeta)
        tipFilter = filter
    }

    // MARK: - Public

    /// Releases any held buttons, ends scrolling and returns to idle (the user must
    /// engage again). Call when pausing.
    public func releaseAll() -> [Command] {
        var commands = endActiveGesture()
        if momentumUntil != nil {
            commands.append(.scroll(dx: 0, dy: 0, phase: .momentumEnded))
            momentumUntil = nil
        }
        mode = .idle
        resetTracking()
        return commands
    }

    public func process(_ frame: HandFrame) -> EngineOutput {
        let t = frame.timestamp
        var commands = continueMomentum(at: t)

        let candidates = frame.hands.compactMap { HandMetrics(hand: $0, minConfidence: settings.minJointConfidence) }
        guard let primaryIndex = pickPrimary(candidates) else {
            return EngineOutput(commands: commands + handLost(at: t), halo: haloForMissingHand())
        }

        let metrics = candidates[primaryIndex]
        let secondary = candidates.indices.first { $0 != primaryIndex }.map { candidates[$0] }
        lastHandSeen = t
        lastPrimaryPalm = metrics.palmCenter

        let pose = primaryClassifier.classify(metrics, settings: settings)
        let secondaryPose = secondary.map { secondaryClassifier.classify($0, settings: settings) }
        if secondary == nil { secondaryClassifier.reset() }

        let filtered = filter.filter(metrics.palmCenter, at: t)
        let delta = lastFilteredPalm.map { filtered - $0 } ?? .zero
        let dt = lastTime.map { t - $0 } ?? 0
        defer {
            lastFilteredPalm = filtered
            lastTime = t
        }

        if mode == .idle {
            return EngineOutput(commands: commands, halo: updateIdle(pose: pose, metrics: metrics, at: t))
        }

        // Fist held → stop.
        if pose.fist {
            fistSince = fistSince ?? t
            if t - fistSince! >= settings.fistDisengageHold {
                commands += disengage()
                needsOpenPalm = true
                return EngineOutput(commands: commands, halo: HaloState(mode: .stopped))
            }
        } else {
            fistSince = nil
        }

        let twoHands = secondary != nil

        switch mode {
        case .idle:
            break

        case .hover:
            if settings.zoomEnabled, twoHands, pose.indexPinched, secondaryPose?.indexPinched == true, let secondary {
                mode = .zooming
                zoomAnchor = metrics.pinchPoint.distance(to: secondary.pinchPoint)
            } else if pose.indexPinched, !twoHands {
                pressClickCount = clickCount(at: t)
                commands.append(.buttonDown(.left, clickCount: pressClickCount))
                mode = .pressing
                pressStartTime = t
                pressStartPalm = filtered
                freezeUntil = t + settings.clickFreeze
            } else if pose.middlePinched, !twoHands {
                mode = .rightPressing
                pressStartTime = t
                rightDown = false
            } else if let gesture = startGesture(pose, at: t) {
                mode = gesture
            }
            // Holding the two- or three-finger pose keeps the pointer still.
            if mode == .hover, gesturePose == nil {
                commands += movePointer(delta: delta, dt: dt, palm: filtered, aspect: frame.aspect, at: t)
            }

        case .pressing:
            if !pose.indexPinched {
                commands.append(.buttonUp(.left, clickCount: pressClickCount))
                registerClick(at: pressStartTime)
                mode = .hover
            } else if t - pressStartTime >= settings.dragHoldTime
                        || filtered.distance(to: pressStartPalm) > settings.dragDeadzone {
                mode = .dragging
            }

        case .dragging:
            if !pose.indexPinched {
                commands.append(.buttonUp(.left, clickCount: pressClickCount))
                mode = .hover
            } else {
                commands += movePointer(delta: delta, dt: dt, palm: filtered, aspect: frame.aspect, at: t)
            }

        case .rightPressing:
            if !pose.middlePinched {
                if rightDown { commands.append(.buttonUp(.right, clickCount: 1)) }
                mode = .hover
            } else if !rightDown, t - pressStartTime >= settings.rightClickHold {
                commands.append(.buttonDown(.right, clickCount: 1))
                rightDown = true
            }

        case .scrolling:
            primaryClassifier.blockPinches()
            if !poseHeld(pose.keepsTwoFinger, at: t) {
                commands += endScroll(at: t)
                mode = .hover
            } else if let action = swipeAction(filtered, metrics.scale, twoFinger: true) {
                commands.append(.action(action))
            } else {
                // While the pose is briefly lost (blur, or fingers relaxing) the tips may jump:
                // follow them without scrolling.
                commands += scroll(tip: metrics.twoFingerTip, at: t, dt: dt, apply: pose.keepsTwoFinger)
            }

        case .swiping:
            primaryClassifier.blockPinches()
            if !poseHeld(pose.keepsThreeFinger, at: t) {
                mode = .hover
            } else if let action = swipeAction(filtered, metrics.scale, twoFinger: false) {
                commands.append(.action(action))
            }

        case .zooming:
            guard let secondary, pose.indexPinched, secondaryPose?.indexPinched == true, let anchor = zoomAnchor else {
                mode = .hover
                zoomAnchor = nil
                break
            }
            let distance = metrics.pinchPoint.distance(to: secondary.pinchPoint)
            if distance > anchor * (1 + settings.zoomStep) {
                commands.append(.action(.zoomIn))
                zoomAnchor = distance
            } else if distance < anchor * (1 - settings.zoomStep) {
                commands.append(.action(.zoomOut))
                zoomAnchor = distance
            }
        }

        return EngineOutput(commands: commands, halo: halo(metrics: metrics))
    }

    // MARK: - Hands

    /// Keeps following the same hand: the one nearest to where the primary hand was,
    /// or the biggest (closest to the camera) when starting fresh.
    private func pickPrimary(_ metrics: [HandMetrics]) -> Int? {
        guard !metrics.isEmpty else { return nil }
        if let last = lastPrimaryPalm, mode != .idle {
            return metrics.indices.min { metrics[$0].palmCenter.distance(to: last) < metrics[$1].palmCenter.distance(to: last) }
        }
        return metrics.indices.max { metrics[$0].scale < metrics[$1].scale }
    }

    private func handLost(at t: Double) -> [Command] {
        arming = nil
        fistSince = nil
        gesturePose = nil
        guard let seen = lastHandSeen, t - seen >= settings.lostHandTimeout else { return [] }
        needsOpenPalm = false  // a fresh hand can start relaxed again
        return mode == .idle ? [] : disengage()
    }

    private func haloForMissingHand() -> HaloState {
        mode == .idle ? .hidden : HaloState(mode: .hover)
    }

    // MARK: - Engage

    /// A relaxed or open hand (not a fist or pinch) held still for `engageHold` starts AirHalo.
    private func updateIdle(pose: Pose, metrics: HandMetrics, at t: Double) -> HaloState {
        let ready = needsOpenPalm ? pose.openPalm : !(pose.fist || pose.indexPinched || pose.middlePinched)
        guard ready else {
            arming = nil
            return needsOpenPalm ? HaloState(mode: .stopped) : .hidden
        }
        if let arming, metrics.palmCenter.distance(to: arming.palm) <= settings.engageMaxDrift * metrics.scale {
            // Still holding still.
        } else {
            arming = (t, metrics.palmCenter)
        }
        let progress = settings.engageHold > 0 ? (t - arming!.since) / settings.engageHold : 1
        guard progress >= 1 else { return HaloState(mode: .arming, armingProgress: progress) }
        mode = .hover
        arming = nil
        needsOpenPalm = false
        freezeUntil = t
        lastPointerTarget = nil
        return HaloState(mode: .hover)
    }

    private func disengage() -> [Command] {
        let commands = endActiveGesture()
        mode = .idle
        arming = nil
        fistSince = nil
        gesturePose = nil
        lastPrimaryPalm = nil
        primaryClassifier.reset()
        secondaryClassifier.reset()
        return commands
    }

    private func endActiveGesture() -> [Command] {
        switch mode {
        case .pressing, .dragging:
            return [.buttonUp(.left, clickCount: pressClickCount)]
        case .rightPressing:
            return rightDown ? [.buttonUp(.right, clickCount: 1)] : []
        case .scrolling:
            return scrollStarted ? [.scroll(dx: 0, dy: 0, phase: .ended)] : []
        case .idle, .hover, .swiping, .zooming:
            return []
        }
    }

    private func resetTracking() {
        filter.reset()
        tipFilter.reset()
        primaryClassifier.reset()
        secondaryClassifier.reset()
        lastFilteredPalm = nil
        lastTime = nil
        lastPrimaryPalm = nil
        lastHandSeen = nil
        arming = nil
        needsOpenPalm = false
        fistSince = nil
        gesturePose = nil
        zoomAnchor = nil
    }

    // MARK: - Two- and three-finger poses

    /// Two fingers raised → scroll, three → swipe, once the pose is held for `scrollHold`.
    private func startGesture(_ pose: Pose, at t: Double) -> Mode? {
        let three = pose.threeFinger && (settings.swipeEnabled || settings.overviewSwipeEnabled)
        let two = pose.twoFinger && settings.scrollEnabled
        guard two || three else {
            gesturePose = nil
            return nil
        }
        if gesturePose?.threeFinger != three { gesturePose = (three, t) }
        guard t - gesturePose!.since >= settings.scrollHold else { return nil }

        gesturePose = nil
        poseLostSince = nil
        swipe.reset()
        swipeDone = false
        if three { return .swiping }
        scrollStarted = false
        scrollVelocity = .zero
        momentumUntil = nil
        lastTip = nil
        tipFilter.reset()
        return .scrolling
    }

    /// Whether the scroll / swipe pose is still held. Lost for less than `poseGrace` (a blurry
    /// frame) still counts.
    private func poseHeld(_ held: Bool, at t: Double) -> Bool {
        poseLostSince = held ? nil : (poseLostSince ?? t)
        return poseLostSince.map { t - $0 < settings.poseGrace } ?? true
    }

    /// The action of a finished swipe, once per pose. Like a trackpad, content follows the
    /// hand: moving three fingers left shows the Space on the right.
    private func swipeAction(_ palm: Vec2, _ scale: Double, twoFinger: Bool) -> SystemAction? {
        guard !swipeDone,
              let direction = swipe.direction(at: palm, scale: scale, minTravel: settings.swipeMinTravel)
        else { return nil }
        let s = settings
        let action: SystemAction?
        switch (direction, twoFinger) {
        case (.left, false): action = s.swipeEnabled ? .spaceRight : nil
        case (.right, false): action = s.swipeEnabled ? .spaceLeft : nil
        case (.up, false): action = s.overviewSwipeEnabled ? .missionControl : nil
        case (.down, false): action = s.overviewSwipeEnabled ? .appExpose : nil
        case (.left, true): action = s.pageSwipeEnabled ? .forward : nil
        case (.right, true): action = s.pageSwipeEnabled ? .back : nil
        case (.up, true), (.down, true): action = nil  // that's scrolling
        }
        if action != nil { swipeDone = true }
        return action
    }

    // MARK: - Pointer

    private func movePointer(delta: Vec2, dt: Double, palm: Vec2, aspect: Double, at t: Double) -> [Command] {
        guard t >= freezeUntil else { return [] }
        switch settings.pointerMode {
        case .relative:
            guard dt > 0, delta != .zero else { return [] }
            let move = PointerMapper.relativeDelta(delta, dt: dt, settings: settings)
            travelSinceClick += move.length
            return [.move(dx: move.x, dy: move.y)]
        case .absolute:
            let p = PointerMapper.absolutePosition(palm, aspect: aspect, settings: settings)
            if let last = lastPointerTarget, p.distance(to: last) < 2e-4 { return [] }  // under half a point
            lastPointerTarget = p
            travelSinceClick += delta.length * settings.minGain
            return [.moveTo(x: p.x, y: p.y)]
        }
    }

    private func clickCount(at t: Double) -> Int {
        if let last = lastClickDownTime,
           t - last <= settings.doubleClickInterval,
           travelSinceClick <= settings.doubleClickRadius {
            return min(lastClickCount + 1, 3)
        }
        return 1
    }

    private func registerClick(at downTime: Double) {
        lastClickDownTime = downTime
        lastClickCount = pressClickCount
        travelSinceClick = 0
    }

    // MARK: - Scroll

    /// Follows the two raised fingertips, so moving the hand up or down scrolls, and so does
    /// bending the fingers toward the camera and back.
    private func scroll(tip: Vec2, at t: Double, dt: Double, apply: Bool) -> [Command] {
        let point = tipFilter.filter(tip, at: t)
        defer { lastTip = point }
        guard apply, let last = lastTip else { return [] }
        let sign = settings.naturalScroll ? 1.0 : -1.0
        let amount = (point - last) * (settings.scrollGain * settings.sensitivity * sign)
        if dt > 0 {
            scrollVelocity = scrollVelocity * 0.6 + (amount / dt) * 0.4
        }
        let phase: ScrollPhase = scrollStarted ? .changed : .began
        scrollStarted = true
        return [.scroll(dx: amount.x, dy: amount.y, phase: phase)]
    }

    private func endScroll(at t: Double) -> [Command] {
        guard scrollStarted else { return [] }
        scrollStarted = false
        if settings.scrollMomentum > 0, scrollVelocity.length > 200 {
            momentumUntil = t + settings.scrollMomentum
            momentumTime = t
        } else {
            scrollVelocity = .zero
        }
        return [.scroll(dx: 0, dy: 0, phase: .ended)]
    }

    private func continueMomentum(at t: Double) -> [Command] {
        guard let until = momentumUntil else { return [] }
        let dt = t - momentumTime
        momentumTime = t
        guard t < until, dt > 0 else {
            momentumUntil = nil
            scrollVelocity = .zero
            return [.scroll(dx: 0, dy: 0, phase: .momentumEnded)]
        }
        let tau = max(settings.scrollMomentum / 3, 0.01)
        scrollVelocity = scrollVelocity * exp(-dt / tau)
        let step = scrollVelocity * dt
        return [.scroll(dx: step.x, dy: step.y, phase: .momentum)]
    }

    // MARK: - Halo

    private func halo(metrics: HandMetrics) -> HaloState {
        let openAt = settings.pinchOpen * 1.6
        let progress = min(max((openAt - metrics.indexPinch) / (openAt - settings.pinchClose), 0), 1)
        let haloMode: HaloState.Mode
        switch mode {
        case .idle: return .hidden
        case .hover: haloMode = .hover
        case .pressing: haloMode = .pressed
        case .dragging: haloMode = .dragging
        case .rightPressing: haloMode = .rightPressed
        case .scrolling: haloMode = .scrolling
        case .swiping: haloMode = .swiping
        case .zooming: haloMode = .zooming
        }
        return HaloState(mode: haloMode, pinchProgress: progress)
    }
}
