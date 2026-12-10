import AirMovKit
import AppKit
import SwiftUI

/// Owns every secondary window: the floating HUDs, settings, the window picker
/// and the area selection overlay.
@MainActor
final class WindowManager: NSObject, NSWindowDelegate {
    private var controlPanel: FloatingPanel?
    private var countdownPanel: FloatingPanel?
    private var thumbnailPanel: FloatingPanel?
    private var thumbnailTimer: Timer?
    private var didPositionControlBar = false

    private var settingsWindow: NSWindow?
    private var pickerWindow: NSWindow?
    private var areaSelector: AreaSelectionController?

    // MARK: - Control bar

    func showControlBar(content: AnyView) {
        let panel = controlPanel ?? FloatingPanel(level: .floating)
        controlPanel = panel

        let hosting = NSHostingView(rootView: content)
        let previousFrame = panel.isVisible ? panel.frame : .zero
        panel.contentView = hosting
        panel.setContentSize(hosting.fittingSize)

        let screen = NSScreen.main ?? NSScreen.screens.first
        if let screen {
            let size = panel.frame.size
            if didPositionControlBar, previousFrame != .zero {
                let top = previousFrame.maxY
                panel.setFrameOrigin(NSPoint(x: previousFrame.minX, y: top - size.height))
            } else {
                let origin = NSPoint(
                    x: screen.frame.midX - size.width / 2,
                    y: screen.visibleFrame.maxY - size.height - 12
                )
                panel.setFrameOrigin(origin)
                didPositionControlBar = true
            }
        }
        panel.orderFrontRegardless()
    }

    func hideControlBar() {
        controlPanel?.orderOut(nil)
    }

    // MARK: - Countdown

    func showCountdown(content: AnyView, on screen: NSScreen?) {
        let panel = countdownPanel ?? FloatingPanel(level: .screenSaver)
        panel.ignoresMouseEvents = true
        panel.isMovableByWindowBackground = false
        countdownPanel = panel

        let hosting = NSHostingView(rootView: content)
        panel.contentView = hosting
        panel.setContentSize(hosting.fittingSize)

        if let screen {
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(
                x: screen.frame.midX - size.width / 2,
                y: screen.frame.midY - size.height / 2
            ))
        }
        panel.orderFrontRegardless()
    }

    func hideCountdown() {
        countdownPanel?.orderOut(nil)
    }

    // MARK: - Post-recording thumbnail

    func showThumbnail(content: AnyView, autoHideAfter: TimeInterval = 9) {
        let panel = thumbnailPanel ?? FloatingPanel(level: .floating)
        thumbnailPanel = panel

        let hosting = NSHostingView(rootView: content)
        panel.contentView = hosting
        panel.setContentSize(hosting.fittingSize)

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(
                x: visible.maxX - size.width - 24,
                y: visible.minY + 24
            ))
        }
        panel.orderFrontRegardless()

        thumbnailTimer?.invalidate()
        thumbnailTimer = Timer.scheduledTimer(withTimeInterval: autoHideAfter, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.hideThumbnail() }
        }
    }

    func hideThumbnail() {
        thumbnailTimer?.invalidate()
        thumbnailTimer = nil
        thumbnailPanel?.orderOut(nil)
    }

    // MARK: - Settings

    func showSettings(content: AnyView) {
        NSApp.activate(ignoringOtherApps: true)
        if let window = settingsWindow {
            window.contentViewController = NSHostingController(rootView: content)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: content)
        hosting.sizingOptions = .preferredContentSize
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 430),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hosting
        window.title = L10n.t(.settingsWindowTitle)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.center()
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    func refreshSettingsContent(_ content: AnyView) {
        guard let window = settingsWindow, window.isVisible else { return }
        window.contentViewController = NSHostingController(rootView: content)
    }

    func closeSettings() {
        settingsWindow?.close()
    }

    // MARK: - Window picker

    func showWindowPicker(content: AnyView) {
        closeWindowPicker()
        NSApp.activate(ignoringOtherApps: true)
        let hosting = NSHostingController(rootView: content)
        hosting.sizingOptions = .preferredContentSize
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hosting
        window.title = L10n.t(.recordWindow)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.center()
        pickerWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    func closeWindowPicker() {
        pickerWindow?.close()
        pickerWindow = nil
    }

    var isWindowPickerVisible: Bool {
        pickerWindow?.isVisible ?? false
    }

    func refreshWindowPickerContent(_ content: AnyView) {
        guard let window = pickerWindow, window.isVisible else { return }
        window.contentViewController = NSHostingController(rootView: content)
    }

    // MARK: - Area selection

    func startAreaSelection(completion: @escaping (AreaSelection?) -> Void) {
        let controller = AreaSelectionController()
        areaSelector = controller
        controller.begin { [weak self] selection in
            self?.areaSelector = nil
            completion(selection)
        }
    }

    func cancelAreaSelection() {
        areaSelector?.cancel()
        areaSelector = nil
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === settingsWindow {
            // Keep the instance so reopening is instant.
        } else if window === pickerWindow {
            pickerWindow = nil
        }
    }
}
