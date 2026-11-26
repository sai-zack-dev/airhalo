import AirHaloBrain
import AppKit

/// Wires the pieces together: camera pipeline → command executor → events, plus the
/// halo, auto-pause, the hotkey and windows.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    let pipeline = Pipeline()
    private let injector = EventInjector()
    private lazy var executor = CommandExecutor(injector: injector)
    private let overlay = HaloOverlay()
    private lazy var cornerPreview = CameraPreviewPanel(model: model, session: pipeline.camera.session)
    private let realInput = RealInputMonitor()
    private var hotkey: Hotkey?
    private(set) lazy var windows = WindowManager(delegate: self)

    private var realInputResume: DispatchWorkItem?
    private var permissionPoll: Timer?
    private var screenLocked = false
    private var sleeping = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        pipeline.onReport = { [weak self] report in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(report) } }
        }
        pipeline.onCommands = { [weak self] commands in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.executor.execute(commands) } }
        }
        model.onSettingsChanged = { [weak self] old in self?.settingsChanged(from: old) }
        model.cameras = CameraService.availableCameras()
        applySettingsToPipeline()

        hotkey = Hotkey { [weak self] in self?.toggleEnabled() }
        realInput.onRealInput = { [weak self] in self?.realInputDetected() }
        realInput.start()
        observeSystem()

        model.refreshPermissions()
        if model.permissionsOK {
            startCameraIfNeeded()
            updateCornerPreview()
        } else {
            windows.showOnboarding()
            startPermissionPolling()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        executor.flush()
        injector.releaseButtons()
        pipeline.stop()
    }

    // MARK: - Enable / disable

    func toggleEnabled() {
        model.settings.enabled.toggle()
    }

    private func settingsChanged(from old: AppSettings) {
        let new = model.settings
        applySettingsToPipeline()
        if new.cameraID != old.cameraID, model.cameraNeeded {
            startCameraIfNeeded(restart: true)
        } else if new.enabled != old.enabled {
            cameraUsersChanged()
        }
        if !new.pauseForVideoCalls, case .videoCall = model.pauseReason { model.pauseReason = nil }
        updateActive()
        updateCornerPreview()
    }

    private func applySettingsToPipeline() {
        var brain = model.settings.brain
        brain.doubleClickInterval = NSEvent.doubleClickInterval
        pipeline.update(settings: brain, mirrored: model.settings.mirror)
        executor.smoothPointer = model.settings.smoothPointer
    }

    // MARK: - Camera

    /// Starts the camera when AirHalo is on or a window shows it.
    func startCameraIfNeeded(restart: Bool = false) {
        guard model.cameraGranted, model.cameraNeeded else { return }
        guard restart || !model.cameraRunning else { updateActive(); return }
        model.cameraError = nil
        pipeline.start(deviceID: model.settings.cameraID) { [weak self] error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.model.cameraRunning = error == nil
                    if error == nil { self.model.cameraStarts += 1 }
                    self.model.cameraError = error?.localizedDescription
                    self.updateActive()
                }
            }
        }
    }

    func stopCamera() {
        pipeline.stop()
        model.cameraRunning = false
        updateActive()
    }

    /// Call after AirHalo turns on/off or a window that shows the camera opens or closes.
    private func cameraUsersChanged() {
        if model.cameraNeeded { startCameraIfNeeded() } else { stopCamera() }
        updateCornerPreview()
    }

    private func updateCornerPreview() {
        cornerPreview.setVisible(model.showsCornerPreview)
    }

    /// Whether the brain runs: for real, or for practice while the tutorial is open.
    private func updateActive() {
        let practicing = model.tutorial != nil && model.cameraRunning
        let active = (model.isActive || practicing) && !sleeping && !screenLocked
        pipeline.setActive(active)
        if !active || practicing {
            executor.flush()
            overlay.hide()
        }
        if !active { model.halo = .hidden }
    }

    // MARK: - Frames

    private func handle(_ report: FrameReport) {
        let output = report.output
        if model.tutorial != nil {
            model.tutorial?.record(output)
        } else {
            executor.execute(output.commands)
            if model.isActive { overlay.update(output.halo) }
        }
        if model.halo != output.halo { model.halo = output.halo }
        if model.showsCamera {
            model.lastFrame = report.frame
            model.fps = report.fps
            model.latencyMs = report.latencyMs
        }
    }

    // MARK: - Auto-pause

    private func realInputDetected() {
        guard model.settings.pauseOnRealInput, model.settings.enabled else { return }
        if model.pauseReason == nil {
            model.pauseReason = .realInput
            updateActive()
        }
        realInputResume?.cancel()
        let resume = DispatchWorkItem { [weak self] in
            guard let self, self.model.pauseReason == .realInput else { return }
            self.model.pauseReason = nil
            self.updateActive()
        }
        realInputResume = resume
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: resume)
    }

    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            let name = app?.localizedName ?? "a call"
            MainActor.assumeIsolated { self?.frontAppChanged(bundleID: bundleID, name: name) }
        }
        workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setSleeping(true) }
        }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setSleeping(false) }
        }
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setLocked(true) }
        }
        distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setLocked(false) }
        }
    }

    private func frontAppChanged(bundleID: String?, name: String) {
        let isCall = model.settings.pauseForVideoCalls && bundleID.map(model.settings.videoCallApps.contains) == true
        if isCall {
            model.pauseReason = .videoCall(appName: name)
        } else if case .videoCall = model.pauseReason {
            model.pauseReason = nil
        }
        updateActive()
    }

    private func setSleeping(_ value: Bool) {
        sleeping = value
        if value {
            pipeline.stop()
            model.cameraRunning = false
        } else {
            startCameraIfNeeded()
        }
        updateActive()
    }

    private func setLocked(_ value: Bool) {
        screenLocked = value
        if value {
            pipeline.stop()
            model.cameraRunning = false
        } else {
            startCameraIfNeeded()
        }
        updateActive()
    }

    // MARK: - Permissions

    func startPermissionPolling() {
        permissionPoll?.invalidate()
        permissionPoll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let wasOK = self.model.permissionsOK
                self.model.refreshPermissions()
                if self.model.permissionsOK {
                    self.permissionPoll?.invalidate()
                    self.permissionPoll = nil
                    if !wasOK { self.cameraUsersChanged() }
                }
            }
        }
    }

    // MARK: - Tutorial

    /// Practice starts from scratch: the user shows an open palm again.
    func tutorialOpened() {
        guard model.tutorial == nil else { return }
        model.tutorial = Tutorial(settings: model.settings.brain)
        pipeline.reset()
        cameraUsersChanged()
        updateActive()
    }

    func tutorialClosed() {
        model.tutorial = nil
        pipeline.reset()
        cameraUsersChanged()
        updateActive()
    }

    // MARK: - Debug window

    func debugWindowOpened() {
        model.debugWindowOpen = true
        cameraUsersChanged()
    }

    func debugWindowClosed() {
        model.debugWindowOpen = false
        if model.isRecording { stopRecording() }
        cameraUsersChanged()
    }

    func startRecording() {
        model.isRecording = true
        pipeline.startRecording()
    }

    func stopRecording() {
        model.isRecording = false
        pipeline.stopRecording { recording in
            let url = Self.saveRecording(recording)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in self?.model.lastRecordingURL = url }
            }
        }
    }

    nonisolated private static func saveRecording(_ recording: Recording) -> URL? {
        let fm = FileManager.default
        guard let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let folder = support.appendingPathComponent("AirHalo/Recordings", isDirectory: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let url = folder.appendingPathComponent("recording_\(formatter.string(from: Date())).json")
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(recording).write(to: url)
            return url
        } catch {
            return nil
        }
    }
}
