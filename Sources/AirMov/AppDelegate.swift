import AirMovKit
import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let coordinator: AppCoordinator
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var cancellables: Set<AnyCancellable> = []
    private var terminationTimeout: DispatchWorkItem?
    private var screenPermissionAtLaunch = Permissions.screenRecording.isGranted
    private var didOfferRelaunch = false

    override init() {
        coordinator = AppCoordinator()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        buildMainMenu()
        setupStatusItem()
        setupPopover()

        coordinator.dismissPopover = { [weak self] in
            self?.closePopover()
        }
        coordinator.onLanguageChanged = { [weak self] in
            self?.rebuildPopover()
        }
        coordinator.refreshHotKey()
        coordinator.startIOSMonitoring()
        observeRecorder()
        observePermissionChanges()
        updateStatusItem()

        if !Permissions.screenRecording.isGranted {
            // First launch: send the user straight to the permission pane.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.coordinator.openSettings(tab: .permissions)
            }
        }

        if CommandLine.arguments.contains("--demo-ui") {
            runUIDemo()
        }
    }

    /// Development helper: shows the windows once and records their window
    /// numbers so a screenshot of a single window can be taken with
    /// screencapture -l. Only compiled into debug builds.
    private func runUIDemo() {
        #if DEBUG
        let logURL = URL(fileURLWithPath: "build/demo-ids.txt")
        try? FileManager.default.createDirectory(
            at: logURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        func log(_ text: String) {
            guard let handle = try? FileHandle(forWritingTo: logURL) else { return }
            handle.seekToEndOfFile()
            handle.write(Data((text + "\n").utf8))
            try? handle.close()
        }

        let scenario = CommandLine.arguments.firstIndex(of: "--demo-ui").flatMap { index -> String? in
            index + 1 < CommandLine.arguments.count ? CommandLine.arguments[index + 1] : nil
        } ?? "all"

        #if DEBUG
        FloatingPanel.demoAllowsCapture = true
        #endif

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }

            if scenario == "panels" {
                self.coordinator.demoShowControlBar()
                self.coordinator.demoShowThumbnail()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    for window in NSApp.windows where window.isVisible {
                        log("window n=\(window.windowNumber) level=\(window.level.rawValue) frame=\(window.frame)")
                    }
                }
                return
            }

            if scenario == "popover" {
                NSApp.activate(ignoringOtherApps: true)
                self.togglePopover()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    log("popoverShown \(self.popover.isShown)")
                    for window in NSApp.windows where window.isVisible {
                        log("window n=\(window.windowNumber) level=\(window.level.rawValue) frame=\(window.frame)")
                    }
                }
                return
            }

            if scenario == "receiver" {
                self.coordinator.demoStartReceiver()
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                    log("receiver state: \(String(describing: self.coordinator.airPlayReceiver.state))")
                }
                return
            }

            if scenario == "wireless" {
                self.coordinator.openWirelessMirror()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    for window in NSApp.windows where window.isVisible {
                        log("window n=\(window.windowNumber) level=\(window.level.rawValue) frame=\(window.frame) title=\(window.title)")
                    }
                }
                return
            }

            if scenario == "mirror" {
                self.coordinator.demoOpenMirror()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    for window in NSApp.windows where window.isVisible {
                        log("window n=\(window.windowNumber) level=\(window.level.rawValue) frame=\(window.frame)")
                    }
                }
                return
            }

            if scenario == "picker" {
                self.coordinator.openWindowPicker()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    log("picker: \(self.coordinator.windowCandidates.count) windows")
                    for candidate in self.coordinator.windowCandidates.prefix(10) {
                        log("picker: \(candidate.appName) | \(candidate.title) | \(Int(candidate.size.width))x\(Int(candidate.size.height)) icon=\(candidate.icon != nil)")
                    }
                    for window in NSApp.windows where window.isVisible {
                        log("window n=\(window.windowNumber) level=\(window.level.rawValue) frame=\(window.frame)")
                    }
                }
                return
            }

            if scenario == "record" {
                self.coordinator.openSettings(tab: .general)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    guard let window = NSApp.windows.first(where: { $0.isVisible && $0.level.rawValue == 0 }) else {
                        log("record: no window")
                        return
                    }
                    log("record: window \(window.windowNumber)")
                    self.coordinator.demoRecordWindow(windowID: CGWindowID(window.windowNumber), seconds: 3.5)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 7) {
                        log("record: phase \(String(describing: self.coordinator.recorder.phase))")
                        if let result = self.coordinator.lastResult {
                            log("record: result \(result.url.path) dur=\(String(format: "%.2f", result.duration)) size=\(result.pixelWidth)x\(result.pixelHeight) audio=\(result.hasAudio) bytes=\(result.fileSize)")
                        } else {
                            log("record: no result")
                        }
                    }
                }
                return
            }

            let tab: SettingsTab
            switch scenario {
            case "permissions": tab = .permissions
            case "capture": tab = .capture
            case "hotkey": tab = .hotkey
            case "about": tab = .about
            default: tab = .general
            }
            self.coordinator.openSettings(tab: tab)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                for window in NSApp.windows where window.isVisible && window.level.rawValue == 0 {
                    log("settings \(window.windowNumber) \(window.frame)")
                }
                if scenario == "all" {
                    self.togglePopover()
                    self.coordinator.demoShowControlBar()
                    self.coordinator.demoShowThumbnail()
                }
            }
        }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.airPlayReceiver.stop()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let recorder = coordinator.recorder
        guard recorder.phase.isCapturing || recorder.isFinalizing else {
            return .terminateNow
        }
        recorder.stop()
        let work = DispatchWorkItem {
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        terminationTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
        recorder.$phase
            .filter { $0 == .idle }
            .first()
            .sink { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    NSApp.reply(toApplicationShouldTerminate: true)
                }
            }
            .store(in: &cancellables)
        return .terminateLater
    }

    // MARK: - Status item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = symbol("record.circle")
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            button.toolTip = L10n.t(.appName)
        }
        statusItem = item
    }

    private func symbol(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "AirMov")
        image?.isTemplate = true
        return image
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        guard let item = statusItem else { return }
        let menu = NSMenu()
        let settingsItem = NSMenuItem(title: L10n.t(.settings), action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: L10n.t(.quit), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.target = NSApp
        menu.addItem(quitItem)
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let phase = coordinator.recorder.phase
        button.contentTintColor = nil

        switch phase {
        case .idle:
            button.image = symbol("record.circle")
            button.title = ""
        case .preparing:
            button.image = symbol("hourglass")
            button.title = ""
        case .countdown(let count):
            button.image = symbol("record.circle")
            button.title = " \(count)"
        case .recording:
            button.image = symbol("record.circle.fill")
            button.contentTintColor = .systemRed
            button.title = " " + TimeFormat.menuBar(coordinator.recorder.elapsed)
        case .paused:
            button.image = symbol("pause.circle.fill")
            button.contentTintColor = .systemOrange
            button.title = " " + TimeFormat.menuBar(coordinator.recorder.elapsed)
        case .stopping:
            button.image = symbol("arrow.triangle.2.circlepath")
            button.title = ""
        }

        switch phase {
        case .recording, .paused:
            button.toolTip = L10n.t(.controlStateRecording) + " " + TimeFormat.clock(coordinator.recorder.elapsed)
        default:
            button.toolTip = L10n.t(.appName)
        }
    }

    private func observeRecorder() {
        coordinator.recorder.$phase
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.updateStatusItem() }
            }
            .store(in: &cancellables)

        coordinator.recorder.$elapsed
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.updateStatusItem() }
            }
            .store(in: &cancellables)
    }

    // MARK: - Popover

    private func setupPopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = makePopoverContent()
    }

    private func makePopoverContent() -> NSViewController {
        let root = MenuBarView()
            .environmentObject(coordinator)
            .environmentObject(coordinator.settings)
            .environmentObject(coordinator.recorder)
            .environmentObject(coordinator.iosMonitor)
            .environmentObject(coordinator.airPlayReceiver)
        let controller = NSHostingController(rootView: root)
        controller.sizingOptions = .preferredContentSize
        return controller
    }

    private func rebuildPopover() {
        let wasShown = popover.isShown
        if wasShown { closePopover() }
        popover.contentViewController = makePopoverContent()
        updateStatusItem()
    }

    private func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            guard let button = statusItem?.button else { return }
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// Toggling Screen Recording in System Settings does not affect an already
    /// running process, so offer the relaunch as soon as the grant appears.
    private func observePermissionChanges() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPermissionProgress() }
        }
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else {
                    timer.invalidate()
                    return
                }
                self.checkPermissionProgress()
            }
        }
    }

    private func checkPermissionProgress() {
        guard !screenPermissionAtLaunch,
              !didOfferRelaunch,
              Permissions.screenRecording.isGranted
        else { return }
        didOfferRelaunch = true

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.t(.permGranted)
        alert.informativeText = L10n.t(.permRestartHint)
        alert.addButton(withTitle: L10n.t(.permRelaunch))
        alert.addButton(withTitle: L10n.t(.close))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            coordinator.relaunch()
        }
    }

    private func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    // MARK: - Menu actions

    @objc private func openSettingsFromMenu() {
        coordinator.openSettings()
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    // MARK: - Main menu

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: L10n.t(.appName))
        let aboutItem = NSMenuItem(title: L10n.t(.about), action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: L10n.t(.settings), action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        let hideItem = NSMenuItem(title: "隐藏 AirMov", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        hideItem.target = NSApp
        appMenu.addItem(hideItem)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(title: L10n.t(.quit), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.target = NSApp
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
