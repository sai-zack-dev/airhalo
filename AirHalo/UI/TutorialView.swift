import AirHaloBrain
@preconcurrency import AVFoundation
import SwiftUI

/// Teaches each gesture with the live camera and a practice area. Each step ticks off
/// when you do the gesture, then moves on by itself.
struct TutorialView: View {
    @Bindable var model: AppModel
    let delegate: AppDelegate
    let session: AVCaptureSession

    var body: some View {
        Group {
            if !model.cameraGranted {
                message("AirHalo needs the camera to see your hand.", button: "Set up permissions…") {
                    delegate.windows.showOnboarding()
                }
            } else if let tutorial = model.tutorial, let gesture = tutorial.gesture {
                step(gesture, tutorial)
            } else {
                message("You know every gesture. Have fun!", button: "Finish") { delegate.windows.closeTutorial() }
            }
        }
        .padding(20)
        .frame(minWidth: 620, minHeight: 500)
    }

    private func step(_ gesture: Gesture, _ tutorial: Tutorial) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ProgressView(value: Double(tutorial.index), total: Double(tutorial.steps.count)) {
                Text("Step \(tutorial.index + 1) of \(tutorial.steps.count)").font(.caption).foregroundStyle(.secondary)
            }

            HStack(spacing: 14) {
                GestureDemo(gesture: gesture).frame(width: 128, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text(gesture.title).font(.title2.bold())
                    Text(gesture.howTo).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 12) {
                HandPreview(model: model, session: session)
                PracticePad(tutorial: tutorial)
            }
            .frame(height: 220)
            FingerLegend()

            Group {
                if tutorial.isDone {
                    Label("Nice, that's it!", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Label("Try it now with your hand.", systemImage: "hand.wave").foregroundStyle(.secondary)
                }
            }
            .font(.headline)

            Spacer(minLength: 0)

            HStack {
                Button("Back") { go(tutorial.index - 1) }.disabled(tutorial.index == 0)
                Spacer()
                Text("Practice only: your Mac won't react while this window is open.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(tutorial.isDone ? "Next" : "Skip") { go(tutorial.index + 1) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        // Moves on by itself shortly after the gesture is done.
        .task(id: tutorial.isDone ? tutorial.index : -1) {
            guard tutorial.isDone else { return }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { go(tutorial.index + 1) }
        }
    }

    private func go(_ index: Int) {
        model.tutorial?.go(to: index)
    }

    private func message(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "hand.raised.circle").font(.system(size: 48)).foregroundStyle(.teal)
            Text(text).font(.title3)
            Button(button, action: action).buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A safe place to try gestures: a dot stands in for the pointer and shows the halo.
private struct PracticePad: View {
    let tutorial: Tutorial

    var body: some View {
        GeometryReader { geo in
            if let style = tutorial.halo.style {
                let color = Color(nsColor: style.color)
                ZStack {
                    if style.filled { Circle().fill(color.opacity(0.3)) }
                    Circle()
                        .trim(from: 0, to: style.strokeEnd)
                        .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: style.dashed ? [6, 5] : []))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: style.radius * 2, height: style.radius * 2)
                .position(inset(tutorial.dot, in: geo.size))
                .animation(.easeOut(duration: 0.08), value: style.radius)
            } else {
                Text("Practice area").foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .top) {
            if let action = tutorial.lastAction {
                Text(tutorial.isDone ? "Seen: \(action.label)" : "Seen: \(action.label). Relax your fingers and try again.")
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.teal.opacity(0.25), in: Capsule())
                    .padding(8)
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    /// Keeps the whole ring inside the pad, even at the edges.
    private func inset(_ p: CGPoint, in size: CGSize) -> CGPoint {
        let r = HaloStyle.maxRadius
        return CGPoint(x: r + p.x * (size.width - 2 * r), y: r + p.y * (size.height - 2 * r))
    }
}

/// A looping animation of the gesture, drawn the same way as the tracked hand.
private struct GestureDemo: View {
    let gesture: Gesture
    private let loop = 2.4  // seconds

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: loop) / loop
            let hands = gesture.demoHands(at: t).map { $0.make() }
            SkeletonOverlay(frame: HandFrame(timestamp: 0, aspect: 4.0 / 3, hands: hands))
        }
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }
}
