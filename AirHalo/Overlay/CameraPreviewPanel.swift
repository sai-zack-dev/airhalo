@preconcurrency import AVFoundation
import AppKit
import SwiftUI

/// A small always-on-top camera view in the top-right corner of the screen. It shows
/// where your hand is and whether tracking works. The pointer passes straight through it.
@MainActor
final class CameraPreviewPanel {
    private let size = NSSize(width: 224, height: 126)
    private let margin: CGFloat = 12
    private let panel: NSPanel

    init(model: AppModel, session: AVCaptureSession) {
        panel = .overlay(size: size, level: .statusBar)
        panel.hasShadow = true
        panel.contentView = NSHostingView(rootView: HandPreview(model: model, session: session, cornerRadius: 12))
    }

    func setVisible(_ visible: Bool) {
        guard visible != panel.isVisible else { return }
        if visible {
            // The screen with the menu bar; placed again each time, in case screens changed.
            if let screen = NSScreen.screens.first {
                let area = screen.visibleFrame
                panel.setFrame(NSRect(x: area.maxX - size.width - margin, y: area.maxY - size.height - margin,
                                      width: size.width, height: size.height), display: false)
            }
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }
}
