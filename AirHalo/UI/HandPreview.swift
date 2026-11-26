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
            CameraPreview(session: session, mirrored: model.settings.mirror, cameraStarts: model.cameraStarts)
            SkeletonOverlay(frame: model.lastFrame,
                            zone: model.settings.brain.pointerMode == .absolute ? model.settings.brain.absoluteZone : nil,
                            raisedAbove: model.settings.brain.fingerRaised)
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
    /// The video connection only exists once the camera runs, and is replaced when the camera
    /// changes. A new value here makes SwiftUI call `updateNSView` to mirror it again.
    let cameraStarts: Int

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

/// One colour per finger, so you can tell them apart on camera.
enum FingerColors {
    static let thumb = Color.pink
    static func of(_ finger: Finger) -> Color { [Color.yellow, .green, .cyan, .purple][finger.rawValue] }
}

/// Which colour is which finger.
struct FingerLegend: View {
    var body: some View {
        HStack(spacing: 12) {
            item("Thumb", FingerColors.thumb)
            ForEach(Finger.allCases, id: \.self) { item(String(describing: $0).capitalized, FingerColors.of($0)) }
            Spacer()
            Text("Big dot: finger up").foregroundStyle(.secondary)
        }
        .font(.caption)
    }

    private func item(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name)
        }
    }
}

/// Draws each hand with one colour per finger; a raised finger gets a big tip dot. In pointing
/// mode it also draws the area that maps onto the screen, and the palm point the pointer follows.
struct SkeletonOverlay: View {
    let frame: HandFrame?
    var zone: ZoneRect?
    var raisedAbove = BrainSettings().fingerRaised

    private static let palm: [Joint] = [.indexMCP, .wrist, .littleMCP, .ringMCP, .middleMCP, .indexMCP]
    private static let thumb: [Joint] = [.wrist, .thumbCMC, .thumbMCP, .thumbIP, .thumbTip]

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
            func dot(_ v: Vec2, _ r: CGFloat, _ color: Color) {
                let p = point(v)
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(color))
            }

            for (index, hand) in frame.hands.enumerated() {
                let opacity = index == 0 ? 1.0 : 0.55
                func line(_ joints: [Joint], _ color: Color) {
                    var path = Path()
                    for (a, b) in zip(joints, joints.dropFirst()) where hand.confidence(a) > 0.3 && hand.confidence(b) > 0.3 {
                        path.move(to: point(hand[a]))
                        path.addLine(to: point(hand[b]))
                    }
                    context.stroke(path, with: .color(color.opacity(opacity)), lineWidth: 3)
                }
                line(Self.palm, .white.opacity(0.6))
                line(Self.thumb, FingerColors.thumb)
                dot(hand[.thumbTip], 5, FingerColors.thumb.opacity(opacity))

                let metrics = HandMetrics(hand: hand)
                for finger in Finger.allCases {
                    let color = FingerColors.of(finger)
                    line((finger.mcp.rawValue...finger.tip.rawValue).compactMap { Joint(rawValue: $0) }, color)
                    let raised = metrics.flatMap { $0.fingerExtension[finger.rawValue] }.map { $0 > raisedAbove } ?? false
                    if hand.confidence(finger.tip) > 0.3 { dot(hand[finger.tip], raised ? 7 : 3.5, color.opacity(opacity)) }
                }
                if index == 0, zone != nil, let palm = metrics?.palmCenter {
                    let p = point(palm)
                    context.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)),
                                   with: .color(.white), lineWidth: 2.5)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
