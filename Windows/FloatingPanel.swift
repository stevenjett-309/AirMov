import AppKit

/// A borderless, non-activating panel used for the floating HUDs.
final class FloatingPanel: NSPanel {
    #if DEBUG
    /// Lets the UI demo capture these panels with screencapture.
    static var demoAllowsCapture = false
    #endif

    init(level: NSWindow.Level) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 60),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        #if DEBUG
        sharingType = FloatingPanel.demoAllowsCapture ? .readOnly : .none
        #else
        sharingType = .none
        #endif
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
