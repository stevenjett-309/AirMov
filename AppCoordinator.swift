import AirMovKit
import AppKit
import AVFoundation
import Combine
import CoreGraphics
import ScreenCaptureKit
import SwiftUI

enum SettingsTab: Hashable {
    case general
    case capture
    case permissions
    case hotkey
    case about
}

/// Glue between the menu bar UI, the recorder state machine and the windows.
@MainActor
final class AppCoordinator: ObservableObject {
    let settings: AppSettings
    let recorder: Recorder
    let iosMonitor = IOSDeviceMonitor()
    let airPlayReceiver = AirPlayReceiver()

    @Published private(set) var languageToken = 0
    @Published private(set) var windowCandidates: [WindowCandidate] = []
    @Published private(set) var isLoadingWindows = false
    @Published private(set) var lastResult: RecordingResult?
    @Published private(set) var lastThumbnail: NSImage?
    @Published var settingsTab: SettingsTab = .general

    /// Set by the app delegate so recording actions can dismiss the popover.
    var dismissPopover: (() -> Void)?
    /// Set by the app delegate to rebuild the popover after a language change.
    var onLanguageChanged: (() -> Void)?

    private let windows = WindowManager()
    private var mirrors: [String: MirrorWindowController] = [:]
    private var wirelessMirrors: [WirelessMirrorWindowController] = []
    @Published private(set) var mirrorWindowIDs: Set<CGWindowID> = []
    private var countdownScreen: NSScreen?
    private var cancellables: Set<AnyCancellable> = []
    private var iconCache: [String: NSImage] = [:]

    init(settings: AppSettings? = nil) {
        self.settings = settings ?? AppSettings.shared
        self.recorder = Recorder()

        recorder.onFinished = { [weak self] result in
            self?.recordingFinished(result)
        }
        recorder.onFailed = { [weak self] error in
            self?.handleFailure(error)
        }
        recorder.onCancelled = { [weak self] in
            self?.windows.hideCountdown()
            self?.windows.hideControlBar()
        }

        recorder.$phase
            .removeDuplicates()
            .sink { [weak self] phase in
                MainActor.assumeIsolated { self?.phaseChanged(phase) }
            }
            .store(in: &cancellables)
    }

    // MARK: - State

    private func phaseChanged(_ phase: Recorder.Phase) {
        switch phase {
        case .idle, .stopping:
            windows.hideControlBar()
            windows.hideCountdown()
        case .preparing:
            windows.hideControlBar()
        case .countdown:
            showCountdown()
            windows.hideControlBar()
        case .recording, .paused:
            windows.hideCountdown()
            showControlBar()
        }
    }

    private func showControlBar() {
        let content = ControlBarView()
            .environmentObject(self)
            .environmentObject(recorder)
        windows.showControlBar(content: AnyView(content))
    }

    private func showCountdown() {
        let content = CountdownOverlayView()
            .environmentObject(recorder)
        windows.showCountdown(content: AnyView(content), on: countdownScreen ?? NSScreen.main)
    }

    // MARK: - Recording entry points

    func recordScreen() {
        dismissPopover?()
        guard ensurePermission() else { return }
        let screen = NSEvent.mouseLocationScreen ?? NSScreen.main
        guard let screen, let displayID = screen.displayID else {
            presentError(RecorderError.targetUnavailable)
            return
        }
        begin(CaptureRequest(kind: .display(displayID: displayID)), on: screen)
    }

    func recordArea() {
        dismissPopover?()
        guard ensurePermission() else { return }
        guard !recorder.phase.isActive else { return }
        windows.startAreaSelection { [weak self] selection in
            guard let self, let selection else { return }
            let screen = NSScreen.screen(with: selection.displayID) ?? NSScreen.main
            self.begin(
                CaptureRequest(kind: .area(displayID: selection.displayID, rect: selection.rect)),
                on: screen
            )
        }
    }

    func openWindowPicker() {
        dismissPopover?()
        guard ensurePermission() else { return }
        windowCandidates = []
        isLoadingWindows = true
        windows.showWindowPicker(content: AnyView(windowPickerContent()))

        Task { [weak self] in
            guard let self else { return }
            do {
                let content = try await SCShareableContent.current
                let candidates = self.makeCandidates(from: content)
                self.windowCandidates = candidates
                self.isLoadingWindows = false
            } catch {
                self.isLoadingWindows = false
                Log.error("Unable to list windows: \(error.localizedDescription)")
                self.closeWindowPicker()
                self.presentError(RecorderError.noContent)
            }
        }
    }

    func closeWindowPicker() {
        windows.closeWindowPicker()
    }

    func startWindowRecording(_ candidate: WindowCandidate) {
        closeWindowPicker()
        begin(CaptureRequest(kind: .window(windowID: candidate.id)), on: NSScreen.main)
    }

    private func begin(_ request: CaptureRequest, on screen: NSScreen?) {
        guard !recorder.phase.isActive else { return }
        countdownScreen = screen ?? NSScreen.main
        recorder.start(request, options: currentOptions())
    }

    func stopRecording() {
        pressPopoverDismiss()
        recorder.stop()
    }

    func togglePause() {
        recorder.togglePause()
    }

    func toggleRecordingFromHotkey() {
        switch recorder.phase {
        case .idle:
            recordScreen()
        case .recording, .paused:
            stopRecording()
        case .preparing, .countdown, .stopping:
            recorder.stop()
        }
    }

    private func pressPopoverDismiss() {
        dismissPopover?()
    }

    private func currentOptions() -> RecordingOptions {
        var options = RecordingOptions(saveDirectory: settings.saveDirectory)
        options.systemAudio = settings.captureSystemAudio
        options.microphone = settings.captureMicrophone
        options.microphoneDeviceID = settings.resolvedMicrophoneDeviceID
        options.frameRate = settings.frameRate
        options.resolution = settings.resolution
        options.codec = settings.codec
        options.showsCursor = settings.showsCursor
        options.showMouseClicks = settings.showMouseClicks
        options.countdown = settings.countdown
        return options
    }

    private func ensurePermission() -> Bool {
        if Permissions.screenRecording.isGranted { return true }
        Permissions.requestScreenRecording()
        presentError(RecorderError.screenPermissionRequired)
        return false
    }

    // MARK: - Results

    private func recordingFinished(_ result: RecordingResult) {
        lastResult = result
        windows.hideControlBar()
        if settings.revealAfterStop {
            RecordingOutput.reveal(result.url)
        }
        guard settings.showThumbnail else { return }
        Task { [weak self] in
            let image = await VideoThumbnail.make(for: result.url)
            guard let self else { return }
            self.lastThumbnail = image
            self.showThumbnailPanel(for: result, image: image)
        }
    }

    private func showThumbnailPanel(for result: RecordingResult, image: NSImage?) {
        let content = ThumbnailView(result: result, thumbnail: image)
            .environmentObject(self)
        windows.showThumbnail(content: AnyView(content))
    }

    func dismissThumbnail() {
        windows.hideThumbnail()
    }

    func openRecording(_ result: RecordingResult) {
        RecordingOutput.open(result.url)
        windows.hideThumbnail()
    }

    func revealRecording(_ result: RecordingResult) {
        RecordingOutput.reveal(result.url)
    }

    private func handleFailure(_ error: Error) {
        windows.hideControlBar()
        windows.hideCountdown()
        presentError(error)
    }

    func presentError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.t(.appName)
        alert.informativeText = error.localizedDescription

        if case .screenPermissionRequired = error as? RecorderError {
            alert.addButton(withTitle: L10n.t(.permOpenSystemSettings))
            alert.addButton(withTitle: L10n.t(.close))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                Permissions.openScreenRecordingSettings()
            }
            return
        }

        alert.addButton(withTitle: L10n.t(.done))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: - Settings

    func openSettings(tab: SettingsTab? = nil) {
        if let tab { settingsTab = tab }
        dismissPopover?()
        windows.showSettings(content: AnyView(settingsContent()))
    }

    private func settingsContent() -> some View {
        SettingsView()
            .environmentObject(self)
            .environmentObject(settings)
    }

    func languageDidChange() {
        languageToken += 1
        windows.refreshSettingsContent(AnyView(settingsContent()))
        if windows.isWindowPickerVisible {
            windows.refreshWindowPickerContent(AnyView(windowPickerContent()))
        }
        onLanguageChanged?()
    }

    private func windowPickerContent() -> some View {
        WindowPickerView()
            .environmentObject(self)
            .environmentObject(settings)
    }

    func refreshHotKey() {
        guard settings.hotkeyEnabled else {
            HotKeyCenter.shared.unregister()
            return
        }
        let registered = HotKeyCenter.shared.register(
            keyCode: settings.hotkeyKeyCode,
            modifiers: settings.hotkeyModifiers
        ) { [weak self] in
            Task { @MainActor in
                self?.toggleRecordingFromHotkey()
            }
        }
        if !registered {
            Log.error("The global shortcut could not be registered.")
        }
    }

    func refreshMicrophones() {
        settings.refreshMicrophoneDevices()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        // The toggle state lives in the settings view; ServiceManagement does the work.
        Log.info("Launch at login set to \(enabled)")
    }

    enum SaveLocation {
        case movies
        case desktop
    }

    func setSaveDirectory(_ location: SaveLocation) {
        let directory: FileManager.SearchPathDirectory = location == .movies ? .moviesDirectory : .desktopDirectory
        if let url = FileManager.default.urls(for: directory, in: .userDomainMask).first {
            settings.saveDirectory = url
        }
    }

    func chooseSaveDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.saveDirectory
        panel.prompt = L10n.t(.choose)
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            settings.saveDirectory = url
        }
    }

    func relaunch() {
        let url = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if let error {
                    Log.error("Relaunch failed: \(error.localizedDescription)")
                }
                NSApp.terminate(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            NSApp.terminate(nil)
        }
    }

    func quit() {
        NSApp.terminate(nil)
    }

    #if DEBUG
    // MARK: - Demo hooks (debug builds only)

    func demoShowControlBar() {
        showControlBar()
    }

    func demoShowThumbnail() {
        let sample = RecordingResult(
            url: URL(fileURLWithPath: "/Users/Shared/Screen Recording 2026-11-23 at 17.02.10.mp4"),
            duration: 94,
            fileSize: 24_800_000,
            pixelWidth: 2560,
            pixelHeight: 1600,
            hasAudio: true
        )
        showThumbnailPanel(for: sample, image: nil)
    }

    func demoShowCountdown() {
        windows.showCountdown(
            content: AnyView(CountdownView(count: 3)),
            on: NSScreen.main
        )
    }

    func demoStartReceiver() {
        airPlayReceiver.start()
    }

    func demoOpenMirror() {
        let device = IOSScreenDevice(
            id: "demo-device",
            name: "iPhone 17 Pro Max",
            modelID: "iOSScreenCapture",
            pixelWidth: 2796,
            pixelHeight: 1290,
            maxFrameRate: 60
        )
        openMirrorWindow(for: device)
    }

    func demoHideHUDs() {
        windows.hideControlBar()
        windows.hideThumbnail()
        windows.hideCountdown()
    }

    /// Records a single window for a few seconds into the temp directory.
    func demoRecordWindow(windowID: CGWindowID, seconds: Double) {
        var options = currentOptions()
        options.countdown = 0
        options.saveDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("airmov-demo", isDirectory: true)
        countdownScreen = NSScreen.main
        recorder.start(CaptureRequest(kind: .window(windowID: windowID)), options: options)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.recorder.stop()
        }
    }
    #endif

    // MARK: - iPhone mirroring

    func startIOSMonitoring() {
        iosMonitor.start()
    }

    func startMirror(_ device: IOSScreenDevice) {
        dismissPopover?()
        Task { [weak self] in
            guard let self else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            if status == .notDetermined {
                let granted = await withCheckedContinuation { continuation in
                    AVCaptureDevice.requestAccess(for: .video) { continuation.resume(returning: $0) }
                }
                if !granted {
                    presentError(MirrorError.cameraDenied)
                    return
                }
            } else if status != .authorized {
                presentError(MirrorError.cameraDenied)
                return
            }
            openMirrorWindow(for: device)
        }
    }

    private func openMirrorWindow(for device: IOSScreenDevice) {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = mirrors[device.id] {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = MirrorWindowController(device: device, alwaysOnTop: settings.mirrorAlwaysOnTop)
        controller.onClose = { [weak self] in
            self?.forgetMirror(deviceID: device.id)
        }
        mirrors[device.id] = controller
        controller.present()
        if let window = controller.window {
            mirrorWindowIDs.insert(CGWindowID(window.windowNumber))
        }
    }

    private func forgetMirror(deviceID: String) {
        if let controller = mirrors.removeValue(forKey: deviceID), let window = controller.window {
            mirrorWindowIDs.remove(CGWindowID(window.windowNumber))
        }
    }

    /// Wireless mirroring: the system mirror window cannot be captured as a
    /// window, so it is read from the display and re-presented as a normal,
    /// window-captureable window.
    func openWirelessMirror() {
        dismissPopover?()
        guard Permissions.screenRecording.isGranted else {
            presentError(RecorderError.screenPermissionRequired)
            return
        }
        Task { [weak self] in
            guard let self else { return }
            var resolved = await MirrorSource.findWindow()
            if resolved == nil {
                resolved = await MirrorSource.displayOnly()
            }
            guard let source = resolved else {
                self.presentWirelessHelp()
                return
            }
            let controller = WirelessMirrorWindowController(
                source: source,
                alwaysOnTop: self.settings.mirrorAlwaysOnTop
            )
            controller.onClose = { [weak self, weak controller] in
                guard let self else { return }
                self.wirelessMirrors.removeAll { $0 === controller }
            }
            self.wirelessMirrors.append(controller)
            controller.present()
        }
    }

    private func presentWirelessHelp() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.t(.iosWireless)
        alert.informativeText = L10n.t(.iosWirelessHint)
        alert.addButton(withTitle: L10n.t(.done))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    func toggleAirPlayReceiver() {
        dismissPopover?()
        airPlayReceiver.toggle()
    }

    func showReceiverHelp() {
        dismissPopover?()
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.t(.receiverHelpTitle)
        alert.informativeText = L10n.t(.receiverHelpText)
        alert.addButton(withTitle: L10n.t(.done))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    func showMirrorHelp() {
        dismissPopover?()
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.t(.iosMirrorHelpTitle)
        alert.informativeText = L10n.t(.iosMirrorHelpText)
        alert.addButton(withTitle: L10n.t(.done))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: - Window list

    private func makeCandidates(from content: SCShareableContent) -> [WindowCandidate] {
        let ownBundleID = Bundle.main.bundleIdentifier
        let ignored: Set<String> = [
            "com.apple.dock",
            "com.apple.WindowManager",
            "com.apple.controlcenter",
            "com.apple.notificationcenterui",
            "com.apple.wallpaper.agent",
            "com.apple.ScreenSaver.Engine",
        ]
        var seen = Set<CGWindowID>()
        var candidates: [WindowCandidate] = []

        for window in content.windows {
            guard window.isOnScreen, window.windowLayer == 0 else { continue }
            guard let application = window.owningApplication else { continue }
            let bundleID = application.bundleIdentifier
            if bundleID == ownBundleID && !mirrorWindowIDs.contains(window.windowID) { continue }
            if ignored.contains(bundleID) { continue }
            guard window.frame.width >= 80, window.frame.height >= 80 else { continue }
            guard seen.insert(window.windowID).inserted else { continue }

            let icon = iconCache[bundleID] ?? appIcon(for: bundleID)
            if let icon { iconCache[bundleID] = icon }
            candidates.append(WindowCandidate(
                id: window.windowID,
                title: window.title ?? "",
                appName: application.applicationName,
                bundleID: bundleID,
                icon: icon,
                size: window.frame.size
            ))
        }

        return candidates.sorted {
            if $0.appName == $1.appName { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            return $0.appName.localizedStandardCompare($1.appName) == .orderedAscending
        }
    }

    private func appIcon(for bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
