import AirMovKit
import AppKit
import CoreGraphics

struct AreaSelection {
    let displayID: CGDirectDisplayID
    /// Rectangle in display points, top-left origin (ScreenCaptureKit space).
    let rect: CGRect
}

/// Full-screen overlays that let the user drag out the area to record.
@MainActor
final class AreaSelectionController {
    private var windows: [AreaOverlayWindow] = []
    private var completion: ((AreaSelection?) -> Void)?
    private var keyMonitor: Any?

    func begin(completion: @escaping (AreaSelection?) -> Void) {
        cancel()
        self.completion = completion
        NSApp.activate(ignoringOtherApps: true)

        for screen in NSScreen.screens {
            guard let displayID = screen.displayID else { continue }
            let window = AreaOverlayWindow(screen: screen, displayID: displayID)
            window.onFinish = { [weak self] rect in
                self?.finish(AreaSelection(displayID: displayID, rect: rect))
            }
            window.onCancel = { [weak self] in
                self?.finish(nil)
            }
            windows.append(window)
            window.orderFrontRegardless()
        }

        // Make the overlay under the pointer the key window so Esc works there.
        let mouseScreen = NSEvent.mouseLocationScreen
        if let mouseScreen,
           let window = windows.first(where: { $0.screenRef === mouseScreen }) {
            window.makeKey()
        } else {
            windows.last?.makeKey()
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // escape
                self?.finish(nil)
                return nil
            }
            return event
        }
    }

    func cancel() {
        cleanup()
        completion = nil
    }

    private func finish(_ selection: AreaSelection?) {
        let completion = self.completion
        cleanup()
        self.completion = nil
        completion?(selection)
    }

    private func cleanup() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        for window in windows {
            window.orderOut(nil)
            window.close()
        }
        windows.removeAll()
    }
}

private final class AreaOverlayWindow: NSWindow {
    let screenRef: NSScreen
    let displayID: CGDirectDisplayID
    var onFinish: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private let selectionView: AreaSelectionView

    init(screen: NSScreen, displayID: CGDirectDisplayID) {
        self.screenRef = screen
        self.displayID = displayID
        self.selectionView = AreaSelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)

        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        sharingType = .none
        animationBehavior = .none
        selectionView.pixelScale = screen.backingScaleFactor
        contentView = selectionView

        selectionView.onSelection = { [weak self] rect in
            let topLeft = CGRect(
                x: rect.minX,
                y: screen.frame.height - rect.maxY,
                width: rect.width,
                height: rect.height
            )
            self?.onFinish?(topLeft)
        }
        selectionView.onCancel = { [weak self] in
            self?.onCancel?()
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class AreaSelectionView: NSView {
    var onSelection: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    var pixelScale: CGFloat = 2

    private var anchor: NSPoint?
    private var current: NSPoint?

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    // The overlay is usually the first thing the pointer touches after the
    // menu bar popover closes, so the drag has to start on the first click.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    private var selectionRect: CGRect? {
        guard let anchor, let current else { return nil }
        let rect = NSRect(
            x: min(anchor.x, current.x),
            y: min(anchor.y, current.y),
            width: abs(anchor.x - current.x),
            height: abs(anchor.y - current.y)
        )
        return rect.intersection(bounds)
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        anchor = convert(event.locationInWindow, from: nil)
        current = anchor
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            anchor = nil
            current = nil
            needsDisplay = true
        }
        guard let rect = selectionRect, rect.width >= 24, rect.height >= 24 else { return }
        onSelection?(rect)
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSColor.black.withAlphaComponent(0.34)
        dim.setFill()
        if let selection = selectionRect {
            let path = NSBezierPath(rect: bounds)
            path.append(NSBezierPath(rect: selection))
            path.windingRule = .evenOdd
            path.fill()

            NSColor.white.withAlphaComponent(0.95).setStroke()
            let border = NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5))
            border.lineWidth = 1
            border.stroke()

            let accent = NSColor.controlAccentColor
            accent.setStroke()
            let accentBorder = NSBezierPath(rect: selection.insetBy(dx: 0.5, dy: 0.5))
            accentBorder.lineWidth = 1.5
            accentBorder.stroke()

            drawSizeLabel(for: selection)
        } else {
            bounds.fill()
            drawHint()
        }
    }

    private func drawSizeLabel(for rect: CGRect) {
        let width = Int((rect.width * pixelScale).rounded())
        let height = Int((rect.height * pixelScale).rounded())
        let text = "\(width) × \(height)"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        let padding = NSSize(width: 8, height: 4)
        var origin = NSPoint(
            x: rect.midX - (size.width + padding.width * 2) / 2,
            y: rect.minY - size.height - padding.height * 2 - 8
        )
        if origin.y < bounds.minY + 8 {
            origin.y = rect.maxY + 8
        }
        origin.x = max(bounds.minX + 8, min(origin.x, bounds.maxX - size.width - padding.width * 2 - 8))
        let bubble = NSRect(x: origin.x, y: origin.y, width: size.width + padding.width * 2, height: size.height + padding.height * 2)
        let path = NSBezierPath(roundedRect: bubble, xRadius: 5, yRadius: 5)
        NSColor.black.withAlphaComponent(0.68).setFill()
        path.fill()
        text.draw(at: NSPoint(x: bubble.minX + padding.width, y: bubble.minY + padding.height), withAttributes: attributes)
    }

    private func drawHint() {
        let title = L10n.t(.areaHint) + " · " + L10n.t(.areaCancelHint)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92),
        ]
        let size = title.size(withAttributes: attributes)
        let padding = NSSize(width: 16, height: 9)
        let bubble = NSRect(
            x: bounds.midX - (size.width + padding.width * 2) / 2,
            y: bounds.midY - (size.height + padding.height * 2) / 2,
            width: size.width + padding.width * 2,
            height: size.height + padding.height * 2
        )
        let path = NSBezierPath(roundedRect: bubble, xRadius: 9, yRadius: 9)
        NSColor.black.withAlphaComponent(0.66).setFill()
        path.fill()
        title.draw(at: NSPoint(x: bubble.minX + padding.width, y: bubble.minY + padding.height), withAttributes: attributes)
    }
}
