import AirHaloBrain
import AppKit
import QuartzCore

/// Runs brain commands on the main thread.
///
/// The camera delivers 30–60 frames a second, but displays refresh at 60–120 Hz. With
/// smoothing on, each pointer move and scroll step is spread across the display frames until
/// the next camera frame arrives, so they glide instead of stepping. Other commands first
/// flush anything pending, so clicks land where the pointer is and scroll phases stay in order.
@MainActor
final class CommandExecutor: NSObject {
    let injector: EventInjector
    var smoothPointer = true

    private var move = Glide()
    private var scroll = Glide()
    /// `.changed` (hand on the "trackpad") or `.momentum` (coasting) for the pending scroll.
    private var scrollPhase = ScrollPhase.changed
    private var lastArrival: CFTimeInterval = 0
    private var frameInterval: CFTimeInterval = 1.0 / 30
    private var lastTick: CFTimeInterval = 0
    private var displayLink: CADisplayLink?

    init(injector: EventInjector) {
        self.injector = injector
        super.init()
    }

    func execute(_ commands: [Command]) {
        for command in commands {
            switch command {
            case let .move(dx, dy) where smoothPointer:
                queue(&move, CGVector(dx: dx, dy: dy))
            case let .moveTo(x, y) where smoothPointer:
                // Glide to the target; movement still queued already counts towards it.
                let target = injector.desktopPoint(CGPoint(x: x, y: y))
                let now = injector.currentLocation()
                queue(&move, CGVector(dx: target.x - now.x - move.pending.dx, dy: target.y - now.y - move.pending.dy))
            case let .scroll(dx, dy, phase) where smoothPointer && (phase == .changed || phase == .momentum):
                if phase != scrollPhase { flushScroll() }
                scrollPhase = phase
                queue(&scroll, CGVector(dx: dx, dy: dy))
            default:
                flush()
                injector.perform(command)
            }
        }
    }

    /// Posts anything still waiting.
    func flush() {
        let delta = move.takeAll()
        if delta != .zero { injector.move(by: delta) }
        flushScroll()
    }

    private func flushScroll() {
        let delta = scroll.takeAll()
        if delta != .zero { injector.perform(.scroll(dx: delta.dx, dy: delta.dy, phase: scrollPhase)) }
    }

    private func queue(_ glide: inout Glide, _ delta: CGVector) {
        let now = CACurrentMediaTime()
        let gap = now - lastArrival
        if gap > 0.004, gap < 0.2 { frameInterval = frameInterval * 0.8 + gap * 0.2 }
        lastArrival = now
        glide.add(delta, over: min(max(frameInterval, 1.0 / 240), 0.1))
        startDisplayLinkIfNeeded()
    }

    private func startDisplayLinkIfNeeded() {
        guard displayLink == nil, let screen = NSScreen.main else { return }
        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        lastTick = CACurrentMediaTime()
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 0.05)
        lastTick = now

        let moveStep = move.step(dt)
        if moveStep != .zero { injector.move(by: moveStep) }
        let scrollStep = scroll.step(dt)
        if scrollStep != .zero { injector.perform(.scroll(dx: scrollStep.dx, dy: scrollStep.dy, phase: scrollPhase)) }

        // Nothing to do for a while: stop ticking to save power.
        if move.pending == .zero, scroll.pending == .zero, now - lastArrival > 0.5 {
            displayLink?.invalidate()
            displayLink = nil
        }
    }
}

/// A movement spread evenly over the time until the next camera frame.
private struct Glide {
    private(set) var pending = CGVector.zero
    private var rate = CGVector.zero  // per second

    mutating func add(_ delta: CGVector, over interval: CFTimeInterval) {
        pending.dx += delta.dx
        pending.dy += delta.dy
        rate = CGVector(dx: pending.dx / interval, dy: pending.dy / interval)
    }

    /// The part to post this display frame.
    mutating func step(_ dt: CFTimeInterval) -> CGVector {
        var step = CGVector(dx: rate.dx * dt, dy: rate.dy * dt)
        if abs(step.dx) > abs(pending.dx) { step.dx = pending.dx }
        if abs(step.dy) > abs(pending.dy) { step.dy = pending.dy }
        pending.dx -= step.dx
        pending.dy -= step.dy
        return step
    }

    mutating func takeAll() -> CGVector {
        defer { self = Glide() }
        return pending
    }
}
