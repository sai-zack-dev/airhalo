import AirHaloBrain
@preconcurrency import AVFoundation
import SwiftUI

/// The live camera with the tracked hand drawn on top, plus a status line that says
/// whether the camera works and what the hand is doing. Used by the corner preview,
/// the tutorial and the Debug window.
struct HandPreview: View {
    let model: AppModel
    let session: AVCaptureSession
    var cornerRadius: CGFloat = 8

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            CameraPreview(session: session, mirrored: model.settings.mirror)
            SkeletonOverlay(frame: model.lastFrame, zone: model.settings.brain.pointerMode == .absolute
                            ? model.settings.brain.absoluteZone : nil)
            let status = model.trackingStatus
            HStack(spacing: 5) {
                Circle().fill(status.color).frame(width: 7, height: 7)
                Text(status.text).lineLimit(1)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(6)
        }
        .aspectRatio(model.lastFrame?.aspect ?? 16.0 / 9.0, contentMode: .fit)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

extension AppModel {
    /// Is the camera working, is a hand in view, and what is it doing?
    var trackingStatus: (text: String, color: Color) {
        if !cameraGranted { return ("No camera permission", .red) }
        if !cameraRunning { return (cameraError ?? "Camera off", .red) }
        guard let frame = lastFrame, !frame.hands.isEmpty else { return ("No hand in view", .orange) }
        if tutorial == nil, !isActive { return ("Hand found · paused", .yellow) }
        return (halo.mode.label, halo.isEngaged ? .green : .yellow)
    }
}

/// Live camera image (mirrored to match the tracking coordinates).
private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    let mirrored: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer = layer
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let connection = (view.layer as? AVCaptureVideoPreviewLayer)?.connection,
              connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = mirrored
    }
}

/// Draws the 21 joints and the bones between them. In pointing mode it also draws the
/// area that maps onto the screen, and the palm point the pointer follows.
struct SkeletonOverlay: View {
    let frame: HandFrame?
    let zone: ZoneRect?

    private static let bones: [(Joint, Joint)] = {
        var bones: [(Joint, Joint)] = [(.wrist, .thumbCMC), (.thumbCMC, .thumbMCP), (.thumbMCP, .thumbIP), (.thumbIP, .thumbTip)]
        for finger in Finger.allCases {
            let base = finger.mcp.rawValue
            bones.append((.wrist, finger.mcp))
            for offset in 0..<3 {
                bones.append((Joint(rawValue: base + offset)!, Joint(rawValue: base + offset + 1)!))
            }
        }
        bones += [(.indexMCP, .middleMCP), (.middleMCP, .ringMCP), (.ringMCP, .littleMCP)]
        return bones
    }()

    var body: some View {
        Canvas { context, size in
            if let zone {
                let rect = CGRect(x: zone.x * size.width, y: zone.y * size.height,
                                  width: zone.width * size.width, height: zone.height * size.height)
                context.stroke(Path(roundedRect: rect, cornerRadius: 4), with: .color(.white.opacity(0.35)),
                               style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            guard let frame else { return }
            func point(_ v: Vec2) -> CGPoint {
                CGPoint(x: v.x / frame.aspect * size.width, y: v.y * size.height)
            }
            if zone != nil, let hand = frame.hands.first, let palm = HandMetrics(hand: hand)?.palmCenter {
                let p = point(palm)
                context.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)),
                               with: .color(.teal), lineWidth: 2.5)
            }
            for (index, hand) in frame.hands.enumerated() {
                let color: Color = index == 0 ? .teal : .orange
                var path = Path()
                for (a, b) in Self.bones where hand.confidence(a) > 0.3 && hand.confidence(b) > 0.3 {
                    path.move(to: point(hand[a]))
                    path.addLine(to: point(hand[b]))
                }
                context.stroke(path, with: .color(color.opacity(0.9)), lineWidth: 2)
                for joint in Joint.allCases where hand.confidence(joint) > 0.3 {
                    let p = point(hand[joint])
                    let r: CGFloat = joint == .thumbTip || joint == .indexTip ? 5 : 3
                    context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(.white))
                }
            }
        }
        .allowsHitTesting(false)
    }
}
