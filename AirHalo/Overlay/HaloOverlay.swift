import AirHaloBrain
import AppKit
import QuartzCore

/// The halo: a ring that follows the pointer while AirHalo is engaged.
/// It shrinks as your pinch closes, so you can see a click coming, and changes
/// colour for drag, right click, scroll and zoom. Clicks pass straight through it.
@MainActor
final class HaloOverlay: NSObject {
    private let size: CGFloat = 96
    private let panel: NSPanel
    private let outline = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let fill = CAShapeLayer()
    private var displayLink: CADisplayLink?
    private var state = HaloState.hidden
    private var isShown = false

    override init() {
        panel = .overlay(size: NSSize(width: size, height: size),
                         level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow))))
        super.init()

        let view = NSView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        view.wantsLayer = true
        panel.contentView = view

        for layer in [fill, outline, ring] {
            layer.frame = view.bounds
            layer.fillColor = nil
            layer.lineCap = .round
            view.layer?.addSublayer(layer)
        }
        outline.strokeColor = NSColor.black.withAlphaComponent(0.35).cgColor
        outline.lineWidth = 5.5
        ring.lineWidth = 3
        panel.alphaValue = 0
    }

    func update(_ newState: HaloState) {
        state = newState
        let shouldShow = newState.style != nil
        if shouldShow != isShown { setShown(shouldShow) }
        guard shouldShow else { return }
        redraw()
    }

    func hide() { update(.hidden) }

    private func setShown(_ show: Bool) {
        isShown = show
        if show {
            followPointer()
            panel.orderFrontRegardless()
            startDisplayLink()
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = show ? 0.12 : 0.25
            panel.animator().alphaValue = show ? 1 : 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isShown else { return }
                self.panel.orderOut(nil)
                self.displayLink?.invalidate()
                self.displayLink = nil
            }
        })
    }

    private func redraw() {
        guard let style = state.style else { return }
        let center = CGPoint(x: size / 2, y: size / 2)
        let radius = style.radius

        // Start at 12 o'clock and go clockwise, so arming fills like a timer.
        let path = CGMutablePath()
        path.addArc(center: center, radius: radius, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.08)
        for layer in [outline, ring] {
            layer.path = path
            layer.strokeEnd = style.strokeEnd
            layer.lineDashPattern = style.dashed ? [6, 5] : nil
        }
        ring.strokeColor = style.color.cgColor
        fill.path = style.filled ? CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil) : nil
        fill.fillColor = style.color.withAlphaComponent(0.3).cgColor
        CATransaction.commit()
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = panel.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        followPointer()
    }

    private func followPointer() {
        let mouse = NSEvent.mouseLocation  // bottom-left origin, same as window frames
        panel.setFrameOrigin(NSPoint(x: mouse.x - size / 2, y: mouse.y - size / 2))
    }
}

/// How the halo looks for a state. Shared by the real halo and the tutorial's practice area.
struct HaloStyle {
    static let maxRadius: CGFloat = 28
    static let minRadius: CGFloat = 11

    var radius: CGFloat
    var color = NSColor.systemTeal
    var filled = false
    var dashed = false
    /// Below 1 while arming: the ring fills like a timer.
    var strokeEnd: CGFloat = 1
}

extension HaloState {
    /// Nil when the halo is hidden.
    var style: HaloStyle? {
        let max = HaloStyle.maxRadius, min = HaloStyle.minRadius
        switch mode {
        case .hidden, .stopped: return nil
        case .arming: return HaloStyle(radius: max, color: .white, strokeEnd: CGFloat(armingProgress))
        case .hover: return HaloStyle(radius: max - (max - min) * CGFloat(pinchProgress))
        case .pressed: return HaloStyle(radius: min, filled: true)
        case .dragging: return HaloStyle(radius: min + 3, color: .systemOrange, filled: true)
        case .rightPressed: return HaloStyle(radius: min, color: .systemPurple, filled: true)
        case .scrolling: return HaloStyle(radius: max - 6, color: .systemBlue, dashed: true)
        case .swiping: return HaloStyle(radius: max - 6, color: .systemGreen, dashed: true)
        case .zooming: return HaloStyle(radius: max, color: .systemYellow, dashed: true)
        }
    }

    /// Engaged: the pointer follows the hand.
    var isEngaged: Bool { style != nil && mode != .arming }
}

extension HaloState.Mode {
    /// What the hand is doing, in a few words.
    var label: String {
        switch self {
        case .hidden: "Show your hand and hold it still to start"
        case .stopped: "Stopped: show an open palm to start again"
        case .arming: "Hold still…"
        case .hover: "Ready: move to point"
        case .pressed: "Click"
        case .dragging: "Dragging"
        case .rightPressed: "Right click"
        case .scrolling: "Scrolling"
        case .swiping: "Three fingers: move to swipe"
        case .zooming: "Zooming"
        }
    }
}

extension NSPanel {
    /// A borderless, see-through panel on every Space that clicks pass straight through.
    @MainActor
    static func overlay(size: NSSize, level: NSWindow.Level) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        return panel
    }
}
