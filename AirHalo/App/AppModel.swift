import AirHaloBrain
import Foundation
import Observation

/// Everything the user can change, saved between launches.
struct AppSettings: Codable, Equatable {
    var enabled = true
    var brain = BrainSettings()
    var cameraID: String?
    /// Mirror the camera like a selfie (on for front-facing cameras).
    var mirror = true
    /// Spread pointer movement across display frames.
    var smoothPointer = true
    /// Small camera view in the top-right corner while AirHalo is on.
    var showPreview = true
    var pauseOnRealInput = true
    var pauseForVideoCalls = true
    var videoCallApps = [
        "us.zoom.xos",
        "com.apple.FaceTime",
        "com.microsoft.teams2",
        "com.microsoft.teams",
        "com.cisco.webexmeetingsapp",
        "Cisco-Systems.Spark",
    ]

    static let storageKey = "AirHalo.settings.v1"

    /// Saved values laid over the defaults, so settings added in a new version
    /// don't throw away the ones the user already saved.
    static func load() -> AppSettings {
        guard let saved = UserDefaults.standard.data(forKey: storageKey),
              let savedJSON = try? JSONSerialization.jsonObject(with: saved),
              let defaultsJSON = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings())),
              let merged = try? JSONSerialization.data(withJSONObject: merge(defaultsJSON, savedJSON)),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: merged)
        else { return AppSettings() }
        return settings
    }

    private static func merge(_ base: Any, _ saved: Any) -> Any {
        guard let base = base as? [String: Any], let saved = saved as? [String: Any] else { return saved }
        return base.merging(saved) { merge($0, $1) }
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

enum PauseReason: Equatable {
    case realInput
    case videoCall(appName: String)
    case screenLocked
    case sleeping

    var description: String {
        switch self {
        case .realInput: "Paused while you use the mouse or keyboard"
        case let .videoCall(name): "Paused during \(name)"
        case .screenLocked: "Paused while the screen is locked"
        case .sleeping: "Paused while the Mac sleeps"
        }
    }
}

/// App state shown in the UI. Main thread only.
@MainActor
@Observable
final class AppModel {
    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            onSettingsChanged?(oldValue)
        }
    }

    // Permissions
    var cameraGranted = Permissions.cameraGranted
    var accessibilityGranted = Permissions.accessibilityGranted
    var permissionsOK: Bool { cameraGranted && accessibilityGranted }

    // Status
    var cameraRunning = false
    var cameraError: String?
    var pauseReason: PauseReason?
    var halo = HaloState.hidden
    var cameras: [CameraInfo] = []

    // Windows that show the camera
    var debugWindowOpen = false
    /// Set while the tutorial window is open.
    var tutorial: Tutorial?

    // Live camera info (updated only while something shows the camera)
    var lastFrame: HandFrame?
    var fps: Double = 0
    var latencyMs: Double = 0

    // Debug window recording
    var isRecording = false
    var lastRecordingURL: URL?

    @ObservationIgnored var onSettingsChanged: ((AppSettings) -> Void)?

    init() {
        settings = AppSettings.load()
    }

    func refreshPermissions() {
        cameraGranted = Permissions.cameraGranted
        accessibilityGranted = Permissions.accessibilityGranted
    }

    var isActive: Bool {
        settings.enabled && permissionsOK && cameraRunning && pauseReason == nil
    }

    /// The camera runs while AirHalo is on or a window shows it.
    var cameraNeeded: Bool { settings.enabled || debugWindowOpen || tutorial != nil }

    var showsCornerPreview: Bool { settings.enabled && settings.showPreview && permissionsOK && tutorial == nil }

    /// Something on screen shows the camera and hand.
    var showsCamera: Bool { debugWindowOpen || tutorial != nil || showsCornerPreview }

    var statusText: String {
        if !permissionsOK { return "Needs permissions" }
        if let cameraError { return cameraError }
        if !settings.enabled { return "Off" }
        if let pauseReason { return pauseReason.description }
        if !cameraRunning { return "Starting camera…" }
        return halo.mode.label
    }

    var menuBarSymbol: String {
        if !settings.enabled || !permissionsOK { return "hand.raised.slash" }
        if pauseReason != nil { return "pause.circle" }
        return halo.mode == .hidden || halo.mode == .arming ? "hand.raised" : "hand.raised.fill"
    }
}
