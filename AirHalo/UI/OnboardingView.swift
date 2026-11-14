import SwiftUI

/// First-run setup: camera and Accessibility permission, then how to use it.
struct OnboardingView: View {
    @Bindable var model: AppModel
    let delegate: AppDelegate

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: "hand.raised.circle")
                    .font(.system(size: 44))
                    .foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to AirHalo").font(.title2.bold())
                    Text("Use your hand as a mouse and trackpad, with just your camera.")
                        .foregroundStyle(.secondary)
                }
            }

            PermissionRow(
                number: 1,
                title: "Camera",
                detail: "To see your hand. Video is processed on this Mac and never leaves it.",
                granted: model.cameraGranted,
                buttonTitle: Permissions.cameraStatus == .notDetermined ? "Allow Camera" : "Open Settings"
            ) {
                if Permissions.cameraStatus == .notDetermined {
                    Task {
                        _ = await Permissions.requestCamera()
                        model.refreshPermissions()
                        delegate.startCameraIfNeeded()
                    }
                } else {
                    Permissions.openCameraSettings()
                }
            }

            PermissionRow(
                number: 2,
                title: "Accessibility",
                detail: "To move the pointer, click and scroll. In System Settings, switch AirHalo on. Already on but not working? Select AirHalo, remove it with −, then add it again.",
                granted: model.accessibilityGranted,
                buttonTitle: "Open Settings"
            ) {
                Permissions.promptForAccessibility()
                Permissions.openAccessibilitySettings()
                delegate.startPermissionPolling()
            }

            Label("Next, a short tutorial shows each gesture and lets you practise it with your hand.",
                  systemImage: "graduationcap")
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            HStack {
                Text("\(Hotkey.displayString) turns AirHalo on or off at any time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Skip") { finish() }
                    .disabled(!model.permissionsOK)
                // Practising only needs the camera.
                Button("Start tutorial") {
                    finish()
                    delegate.windows.showTutorial()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.cameraGranted)
            }
        }
        .padding(24)
        .frame(minWidth: 500, minHeight: 360)
    }

    private func finish() {
        delegate.startCameraIfNeeded()
        delegate.windows.closeOnboarding()
    }
}

private struct PermissionRow: View {
    let number: Int
    let title: String
    let detail: String
    let granted: Bool
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title2)
                .foregroundStyle(granted ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if granted {
                Text("Allowed").foregroundStyle(.green)
            } else {
                Button(buttonTitle, action: action)
            }
        }
    }
}
