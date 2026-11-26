import AirHaloBrain
@preconcurrency import AVFoundation
import SwiftUI

/// Camera preview with the tracked skeleton, live numbers, and session recording
/// for tuning and test fixtures.
struct DebugView: View {
    @Bindable var model: AppModel
    let delegate: AppDelegate
    let session: AVCaptureSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HandPreview(model: model, session: session)
            FingerLegend()

            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    stat("State", model.halo.mode.rawValue)
                    stat("Hands", "\(model.lastFrame?.hands.count ?? 0)")
                    stat("FPS", String(format: "%.0f", model.fps))
                    stat("Latency", String(format: "%.0f ms", model.latencyMs))
                }
                .frame(width: 170, alignment: .leading)

                if let hand = model.lastFrame?.hands.first,
                   let metrics = HandMetrics(hand: hand, minConfidence: model.settings.brain.minJointConfidence) {
                    VStack(alignment: .leading, spacing: 4) {
                        stat("Pinch (index)", String(format: "%.2f", metrics.indexPinch))
                        stat("Pinch (middle)", String(format: "%.2f", metrics.middlePinch))
                        stat("Fingers", metrics.fingerExtension.map { $0.map { String(format: "%.1f", $0) } ?? "–" }.joined(separator: " "))
                        stat("Hand size", String(format: "%.3f", metrics.scale))
                    }
                } else {
                    Text("No hand").foregroundStyle(.secondary)
                }
                Spacer()
            }
            .font(.system(.callout, design: .monospaced))

            HStack {
                Button {
                    model.isRecording ? delegate.stopRecording() : delegate.startRecording()
                } label: {
                    Label(model.isRecording ? "Stop recording" : "Record", systemImage: model.isRecording ? "stop.circle.fill" : "record.circle")
                }
                .tint(model.isRecording ? .red : nil)

                if let url = model.lastRecordingURL {
                    Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    Text(url.lastPathComponent).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !model.settings.enabled {
                    Text("AirHalo is off: tracking only, the pointer won't move.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 520)
    }

    private func stat(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
    }
}
