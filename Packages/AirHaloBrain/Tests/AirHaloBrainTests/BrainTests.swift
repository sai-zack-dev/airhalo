import Foundation
import Testing
@testable import AirHaloBrain

// MARK: - Filter and measurements

@Test func oneEuroFilterRemovesJitterFromAStillHand() {
    var filter = OneEuroFilter(minCutoff: 1.0, beta: BrainSettings().filterBeta)
    var generator = SeededRandom(seed: 42)
    var raw: [Double] = []
    var smooth: [Double] = []
    for i in 0..<300 {
        let noisy = 0.5 + generator.next(in: -0.005...0.005)
        raw.append(noisy)
        smooth.append(filter.filter(noisy, at: Double(i) / 30))
    }
    #expect(standardDeviation(smooth.suffix(200)) < standardDeviation(raw.suffix(200)) * 0.5)
}

@Test func oneEuroFilterFollowsFastMovement() {
    var filter = OneEuroFilter(minCutoff: 1.0, beta: BrainSettings().filterBeta)
    var last = 0.0
    for i in 0..<30 { last = filter.filter(Double(i) * 0.03, at: Double(i) / 30) }
    // Moving 0.9 units/s: the filtered value should lag by less than 0.1.
    #expect(abs(last - 29 * 0.03) < 0.1)
}

@Test func poseClassifierRecognisesEachShape() throws {
    let settings = BrainSettings()
    func pose(_ hand: DemoHand) throws -> Pose {
        var classifier = PoseClassifier()
        let metrics = try #require(HandMetrics(hand: hand.make()))
        return classifier.classify(metrics, settings: settings)
    }
    #expect(try pose(.openPalm()).openPalm)
    #expect(try pose(.fist()).fist)
    #expect(try pose(.twoFinger()).twoFinger)
    #expect(try pose(.threeFinger()).threeFinger)
    #expect(try pose(.pinching(.index)).indexPinched)
    let middle = try pose(.pinching(.middle))
    #expect(middle.middlePinched && !middle.indexPinched)
    let relaxed = try pose(.relaxed())
    #expect(!relaxed.openPalm && !relaxed.fist && !relaxed.twoFinger && !relaxed.threeFinger && !relaxed.indexPinched)
    // Two fingers bent toward the camera look shorter, but still count as raised.
    #expect(try pose(DemoHand(fingers: [.relaxed, .relaxed, .folded, .folded])).twoFinger)
}

@Test func hiddenFingertipsAreNeitherRaisedNorFolded() throws {
    // The back of the hand faces the camera: the tracker can't see the fingertips.
    var hand = DemoHand.relaxed().make()
    for finger in Finger.allCases { hand.points[finger.tip.rawValue].confidence = 0 }
    hand.points[Joint.thumbTip.rawValue].confidence = 0
    let metrics = try #require(HandMetrics(hand: hand), "the hand is still tracked")
    var classifier = PoseClassifier()
    let pose = classifier.classify(metrics, settings: BrainSettings())
    #expect(!pose.fist, "hidden fingers must not look like a fist (that would stop AirHalo)")
    #expect(!pose.indexPinched && !pose.twoFinger)
}

@Test func threeFingersCountWhenTheFoldedLittleFingerIsHidden() throws {
    // Folding the little finger usually tucks its tip behind the palm or thumb.
    var hand = DemoHand.threeFinger().make()
    hand.points[Joint.littleTip.rawValue].confidence = 0
    var classifier = PoseClassifier()
    #expect(classifier.classify(try #require(HandMetrics(hand: hand)), settings: BrainSettings()).threeFinger)
}

@Test func lowConfidenceHandIsIgnored() {
    var hand = DemoHand.openPalm().make()
    hand.points[Joint.wrist.rawValue].confidence = 0.1
    #expect(HandMetrics(hand: hand) == nil)
}

// MARK: - Engaging (no accidental input)

@Test func aHandPassingThroughOrAFistNeverEngages() {
    var session = Session()
    session.run(2) { t in [.relaxed(at: Vec2(0.4 + 1.0 * t, 0.5))] }  // moving steadily across the view
    session.run(2) { t in [.fist(at: Vec2(1.0 - 0.2 * t, 0.6))] }
    #expect(session.commands.isEmpty)
    #expect(session.lastHalo.mode == .hidden)
}

@Test func aRelaxedHandHeldStillEngages() {
    var session = Session()
    session.hold(0.3, .relaxed())
    #expect(session.lastHalo.mode == .arming)
    #expect(session.lastHalo.armingProgress > 0.5)
    session.hold(0.2, .relaxed())
    #expect(session.lastHalo.mode == .hover)
}

@Test func afterAFistOnlyAnOpenPalmStartsAgain() {
    var session = Session()
    session.engage()
    session.hold(0.9, .fist())
    #expect(session.lastHalo.mode == .stopped)
    session.hold(1.0, .relaxed())
    #expect(session.commands.isEmpty, "a relaxed hand right after stopping stays stopped")
    session.hold(0.5, .openPalm())
    #expect(session.lastHalo.mode == .hover)
}

// MARK: - Pointer

@Test func movingTheEngagedHandMovesThePointer() {
    var session = Session(settings: .trackpadStyle)
    session.engage()
    session.run(0.5) { t in [.openPalm(at: Vec2(0.9 - 0.1 * t, 0.5))] }  // hand moves left in the mirrored image...
    session.run(1.0) { t in [.relaxed(at: Vec2(0.8 + 0.2 * t, 0.5 + 0.1 * t))] } // ...then right and down
    let moves = session.commands.filter { if case .move = $0 { return true }; return false }
    #expect(!moves.isEmpty)
    #expect(session.totalMove.y > 0)
}

@Test func pointingModePutsThePointerWhereTheHandIs() {
    var session = Session()
    // Palm centre sits 0.06 above the synthetic hand's centre; this puts it mid-zone.
    let middle = Vec2(0.5 * 16 / 9, 0.61)
    session.engage(at: middle)
    session.hold(0.5, .openPalm(at: middle))
    #expect(session.commands.isEmpty, "a still hand doesn't resend its position")
    session.hold(0.5, .openPalm(at: Vec2(0.25 * 16 / 9, 0.36)))  // top-left of the zone
    guard case let .moveTo(x, y) = session.commands.last else {
        Issue.record("expected the pointer to move")
        return
    }
    #expect(x < 0.02 && y < 0.02)
}

@Test func fastMovementTravelsFurtherThanSlowMovement() {
    let settings = BrainSettings()
    let slow = PointerMapper.relativeDelta(Vec2(0.001, 0), dt: 1.0 / 30, settings: settings)
    let fast = PointerMapper.relativeDelta(Vec2(0.05, 0), dt: 1.0 / 30, settings: settings)
    #expect(fast.x / 0.05 > slow.x / 0.001 * 3)
}

@Test func absoluteModeMapsTheZoneOntoTheScreen() {
    var settings = BrainSettings()
    settings.absoluteZone = ZoneRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
    let aspect = 2.0
    let centre = PointerMapper.absolutePosition(Vec2(1.0, 0.5), aspect: aspect, settings: settings)
    #expect(abs(centre.x - 0.5) < 1e-9 && abs(centre.y - 0.5) < 1e-9)
    let corner = PointerMapper.absolutePosition(Vec2(0, 0), aspect: aspect, settings: settings)
    #expect(corner == Vec2(0, 0))
}

// MARK: - Click, drag, right click

@Test func quickPinchIsOneClick() {
    var session = Session()
    session.engage()
    session.hold(0.15, .pinching(.index))
    session.hold(0.2, .openPalm())
    #expect(session.summary.leftClicks == 1)
    #expect(session.summary.drags == 0)
    #expect(session.commands.first == .buttonDown(.left, clickCount: 1))
}

@Test func pointerFreezesWhenAPinchStarts() {
    var session = Session()
    session.engage()
    // The hand drifts slightly as it pinches; the click must not move the pointer.
    session.run(0.1) { t in [DemoHand.pinching(.index, at: Vec2(0.9 + 0.003 * t, 0.5))] }
    session.hold(0.1, .openPalm(at: Vec2(0.903, 0.5)))
    let movedWhileDown = session.commands.prefix { $0 != .buttonUp(.left, clickCount: 1) }
        .contains { if case .move = $0 { return true }; if case .moveTo = $0 { return true }; return false }
    #expect(!movedWhileDown)
    #expect(session.summary.leftClicks == 1)
}

@Test func twoQuickPinchesAreADoubleClick() {
    var session = Session()
    session.engage()
    session.hold(0.1, .pinching(.index))
    session.hold(0.1, .openPalm())
    session.hold(0.1, .pinching(.index))
    session.hold(0.1, .openPalm())
    let downs = session.commands.compactMap { command -> Int? in
        if case let .buttonDown(.left, count) = command { return count }
        return nil
    }
    #expect(downs == [1, 2])
}

@Test func heldPinchWithMovementIsADrag() {
    var session = Session()
    session.engage()
    session.hold(0.4, .pinching(.index))
    session.run(0.5) { t in [.pinching(.index, at: Vec2(0.9 + 0.15 * t, 0.5))] }
    session.hold(0.2, .openPalm(at: Vec2(1.05, 0.5)))
    #expect(session.summary.drags == 1)
    #expect(session.summary.leftClicks == 0)
}

@Test func thumbToMiddlePinchIsARightClick() {
    var session = Session()
    session.engage()
    session.hold(0.15, .pinching(.middle))
    session.hold(0.2, .openPalm())
    #expect(session.summary.rightClicks == 1)
    #expect(session.summary.leftClicks == 0)
}

@Test func formingTheScrollPoseNeverRightClicks() {
    var session = Session()
    session.engage()
    // On the way into the scroll pose the middle tip passes the thumb, ring and little folded...
    session.hold(0.3, DemoHand(fingers: [.extended, .extended, .folded, .folded], pinch: .middle))
    // ...or the thumb brushes it for a moment with the hand relaxed.
    session.hold(0.05, .pinching(.middle))
    session.hold(0.3, .twoFinger())
    session.run(0.5) { t in [.twoFinger(at: Vec2(0.9, 0.5 + 0.1 * t))] }
    #expect(session.summary.rightClicks == 0)
    #expect(!session.commands.contains(.buttonDown(.right, clickCount: 1)))
    #expect(session.summary.scrolls == 1)
}

@Test func twoHandsInViewNeverClick() {
    var session = Session()
    session.engage()
    session.hold(0.2, .openPalm())
    session.run(0.4) { _ in [.pinching(.index), .openPalm(at: Vec2(0.4, 0.5))] }
    session.hold(0.2, .openPalm())
    #expect(session.summary.leftClicks == 0)
}

// MARK: - Scroll

@Test func twoFingerPoseScrollsWithTheHand() {
    var session = Session()
    session.engage()
    session.hold(0.3, .twoFinger())
    session.run(0.5) { t in [.twoFinger(at: Vec2(0.9, 0.5 + 0.1 * t))] }   // hand moves down
    session.hold(0.2, .openPalm(at: Vec2(0.9, 0.6)))
    let scrolls = session.commands.compactMap { command -> (Double, ScrollPhase)? in
        if case let .scroll(_, dy, phase) = command { return (dy, phase) }
        return nil
    }
    #expect(scrolls.first?.1 == .began)
    #expect(scrolls.contains { $0.1 == .ended })
    let total = scrolls.filter { $0.1 == .began || $0.1 == .changed }.reduce(0) { $0 + $1.0 }
    #expect(total > 0, "natural scrolling: hand down shows content further up")
    #expect(session.summary.scrolls == 1)
}

@Test func bendingTwoFingersTowardTheCameraScrolls() {
    var session = Session()
    session.engage()
    session.hold(0.3, .twoFinger())
    // The palm stays put; only the fingers bend (they look shorter to the camera).
    session.hold(0.4, DemoHand(fingers: [.relaxed, .relaxed, .folded, .folded]))
    let total = session.commands.reduce(0.0) { sum, command in
        if case let .scroll(_, dy, .changed) = command { return sum + dy }
        return sum
    }
    #expect(total > 100, "fingertips moving down scroll like the hand moving down")
}

@Test func scrollingNeverRightClicksEvenWhenTheMiddleFingerTouchesTheThumb() {
    var session = Session()
    session.engage()
    session.hold(0.3, .twoFinger())
    session.run(0.3) { t in [.twoFinger(at: Vec2(0.9, 0.5 + 0.05 * t))] }
    // Bending the fingers brings the middle tip to the thumb, which looks like a right click.
    let bent = DemoHand(center: Vec2(0.9, 0.55), fingers: [.extended, .extended, .folded, .folded], pinch: .middle)
    session.hold(0.5, bent)
    // The scroll ends (another finger comes up) while the thumb still touches the middle tip.
    session.hold(0.5, DemoHand(center: Vec2(0.9, 0.55), fingers: [.extended, .extended, .extended, .folded], pinch: .middle))
    session.hold(0.5, .relaxed(at: Vec2(0.9, 0.55)))
    #expect(session.summary.rightClicks == 0)
    #expect(session.summary.scrolls == 1)
    // Once the thumb has moved away, a real right click works again.
    session.hold(0.15, .pinching(.middle, at: Vec2(0.9, 0.55)))
    session.hold(0.2, .relaxed(at: Vec2(0.9, 0.55)))
    #expect(session.summary.rightClicks == 1)
}

@Test func fastScrollCoastsAfterLettingGo() {
    var session = Session()
    session.engage()
    session.hold(0.3, .twoFinger())
    session.run(0.2) { t in [.twoFinger(at: Vec2(0.9, 0.5 + 0.2 * t))] }
    session.hold(0.6, .openPalm(at: Vec2(0.9, 0.7)))
    #expect(session.commands.contains { if case .scroll(_, _, .momentum) = $0 { return true }; return false })
    #expect(session.commands.contains(.scroll(dx: 0, dy: 0, phase: .momentumEnded)))
}

// MARK: - Zoom and swipes

@Test func pullingTwoPinchingHandsApartZoomsIn() {
    var session = Session()
    session.engage(at: Vec2(1.0, 0.5))
    session.run(0.2) { _ in [.openPalm(at: Vec2(1.0, 0.5)), .openPalm(at: Vec2(0.6, 0.5))] }
    session.run(0.6) { t in [.pinching(.index, at: Vec2(1.0 + 0.2 * t, 0.5)), .pinching(.index, at: Vec2(0.6 - 0.2 * t, 0.5))] }
    #expect(session.summary.count(.zoomIn) > 0)
    #expect(session.summary.count(.zoomOut) == 0)
    #expect(session.summary.leftClicks == 0)
}

@Test func slowThreeFingerSwipeSwitchesSpaceOnceAndKeepsThePointerStill() {
    var session = Session(settings: .trackpadStyle)
    session.engage(at: Vec2(1.1, 0.5))
    session.hold(0.3, .threeFinger(at: Vec2(1.1, 0.5)))
    session.run(1.5) { t in [.threeFinger(at: Vec2(1.1 - 0.6 * t, 0.5))] }  // slowly left, far
    #expect(session.summary.actions == [.spaceRight: 1])
    #expect(session.totalMove == .zero)
}

@Test func threeFingersUpAndDownOpenMissionControlAndAppExpose() {
    var session = Session()
    session.engage(at: Vec2(0.9, 0.7))
    session.hold(0.3, .threeFinger(at: Vec2(0.9, 0.7)))
    session.run(1.0) { t in [.threeFinger(at: Vec2(0.9, 0.7 - 0.3 * t))] }
    session.hold(0.3, .relaxed(at: Vec2(0.9, 0.4)))  // relax: like lifting off a trackpad
    session.hold(0.3, .threeFinger(at: Vec2(0.9, 0.4)))
    session.run(1.0) { t in [.threeFinger(at: Vec2(0.9, 0.4 + 0.3 * t))] }
    #expect(session.summary.actions == [.missionControl: 1, .appExpose: 1])
}

@Test func aThreeFingerSwipeSurvivesBlurryFrames() {
    var session = Session()
    session.engage(at: Vec2(1.1, 0.5))
    session.hold(0.3, .threeFinger(at: Vec2(1.1, 0.5)))
    session.run(1.0) { t in [abs(t - 0.5) < 0.05 ? .relaxed(at: Vec2(1.1 - 0.4 * t, 0.5)) : .threeFinger(at: Vec2(1.1 - 0.4 * t, 0.5))] }
    session.run(0.1) { _ in [] }  // and the tracker loses the hand briefly
    #expect(session.summary.actions == [.spaceRight: 1])
}

@Test func slowTwoFingerSwipeSidewaysGoesBack() {
    var session = Session()
    session.engage()
    session.hold(0.3, .twoFinger())
    session.run(1.0) { t in [.twoFinger(at: Vec2(0.9 + 0.3 * t, 0.5))] }
    #expect(session.summary.actions == [.back: 1])
}

@Test func movingAnOpenHandNeverSwipes() {
    var session = Session()
    session.engage(at: Vec2(1.1, 0.5))
    session.run(0.3) { t in [.openPalm(at: Vec2(1.1 - 0.5 * t, 0.5))] }  // fast
    session.run(0.3) { t in [.openPalm(at: Vec2(0.6, 0.5 + 0.4 * t))] }
    session.run(2.0) { t in [.relaxed(at: Vec2(0.6 + 0.5 * t, 0.9 - 0.5 * t))] }
    #expect(session.summary.actions.isEmpty)
}

@Test func aBlurryFrameDoesNotEndScrolling() {
    var session = Session()
    session.engage()
    session.hold(0.3, .twoFinger())
    session.run(0.6) { t in [abs(t - 0.5) < 0.05 ? .relaxed(at: Vec2(0.9, 0.5 + 0.1 * t)) : .twoFinger(at: Vec2(0.9, 0.5 + 0.1 * t))] }
    #expect(session.summary.scrolls == 1)
    #expect(!session.commands.contains(.scroll(dx: 0, dy: 0, phase: .ended)))
}

@Test func disabledSwipesDoNothing() {
    var settings = BrainSettings()
    settings.swipeEnabled = false
    settings.overviewSwipeEnabled = false
    var session = Session(settings: settings)
    session.engage(at: Vec2(1.1, 0.6))
    session.hold(0.3, .threeFinger(at: Vec2(1.1, 0.6)))
    session.run(1.0) { t in [.threeFinger(at: Vec2(1.1 - 0.5 * t, 0.6))] }
    #expect(session.summary.actions.isEmpty)
}

// MARK: - Safety

@Test func losingTheHandMidDragReleasesTheButton() {
    var session = Session()
    session.engage()
    session.hold(0.5, .pinching(.index))
    session.run(1.6) { _ in [] }
    #expect(session.commands.last == .buttonUp(.left, clickCount: 1))
    #expect(session.lastHalo.mode == .hidden)
}

@Test func releaseAllLetsGoOfEverything() {
    var session = Session()
    session.engage()
    session.hold(0.5, .pinching(.index))
    #expect(session.engine.releaseAll() == [.buttonUp(.left, clickCount: 1)])
    // After a pause the user has to engage again: a moving hand doesn't.
    session.commands.removeAll()
    session.run(0.5) { t in [.relaxed(at: Vec2(0.9 + 0.3 * t, 0.5))] }
    #expect(session.commands.isEmpty)
}

// MARK: - Recorded sessions

@Test func recordedFixturesMatchTheirExpectations() throws {
    let urls = (Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: "Fixtures") ?? [])
    for url in urls {
        let recording = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url))
        guard let expectation = recording.expect else { continue }
        let engine = GestureEngine()
        let commands = recording.frames.flatMap { engine.process($0).commands }
        let problems = CommandSummary(commands).mismatches(against: expectation)
        #expect(problems.isEmpty, "\(url.lastPathComponent): \(problems.joined(separator: "; "))")
    }
}

// MARK: - Helpers

private func standardDeviation<C: Collection>(_ values: C) -> Double where C.Element == Double {
    guard !values.isEmpty else { return 0 }
    let mean = values.reduce(0, +) / Double(values.count)
    let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
    return variance.squareRoot()
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next(in range: ClosedRange<Double>) -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let unit = Double(state >> 11) / Double(1 << 53)
        return range.lowerBound + (range.upperBound - range.lowerBound) * unit
    }
}
