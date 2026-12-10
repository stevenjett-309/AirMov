import AirMovKit
import AVFoundation
import AppKit
import ScreenCaptureKit

/// A chrome free window that shows the system's wireless mirror.
///
/// The system mirror window cannot be captured as a window, so the content is
/// read from the display (excluding ourselves) and drawn here. The result is a
/// normal application window, which streaming software can capture by window.
final class WirelessMirrorWindowController: NSWindowController, NSWindowDelegate {
    private var session: WirelessMirrorSession
    private var source: MirrorSource
    private let videoView = MirrorVideoView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")
    private let overlay = NSView()
    private var tracker: Timer?
    private var isClosing = false
    private var alwaysOnTop: Bool
    private var hasAutoCrop = false

    var onClose: (() -> Void)?

    init(source: MirrorSource, alwaysOnTop: Bool) {
        self.source = source
        self.alwaysOnTop = alwaysOnTop
        self.session = WirelessMirrorSession(source: source)

        let initialFrame: CGRect = source.isAuto
            ? CGRect(x: 0, y: 0, width: 330, height: 716)
            : source.globalFrame
        let window = MirrorPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.delegate = self
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = true
        window.level = alwaysOnTop ? .floating : .normal
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 180, height: 320)
        window.title = source.title.isEmpty ? L10n.t(.iosWireless) : source.title

        setupContent(in: window)
        session.onSampleBuffer = { [weak self] sampleBuffer in
            DispatchQueue.main.async {
                self?.videoView.enqueue(sampleBuffer)
            }
        }
        session.onStateChange = { [weak self] state in
            self?.apply(state: state)
        }
        session.onAutoCrop = { [weak self] crop in
            self?.applyAutoCrop(crop)
        }
        if source.isAuto {
            window.center()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        tracker?.invalidate()
    }

    func present() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        apply(state: .connecting)
        session.start()
        startTracking()
    }

    override func close() {
        isClosing = true
        tracker?.invalidate()
        tracker = nil
        session.stop()
        window?.close()
    }

    // MARK: - Content

    private func setupContent(in window: NSWindow) {
        let content = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.cgColor

        videoView.translatesAutoresizingMaskIntoConstraints = false
        videoView.configure(crop: source.crop, displaySize: source.displaySize)
        content.addSubview(videoView)

        statusLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        statusLabel.textColor = .white
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(statusLabel)

        hintLabel.font = .systemFont(ofSize: 10.5)
        hintLabel.textColor = NSColor.white.withAlphaComponent(0.55)
        hintLabel.alignment = .center
        hintLabel.maximumNumberOfLines = 3
        hintLabel.lineBreakMode = .byWordWrapping
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(hintLabel)

        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.wantsLayer = true
        overlay.alphaValue = 0
        content.addSubview(overlay)

        let close = makeOverlayButton(symbol: "xmark", action: #selector(closeTapped))
        let pin = makeOverlayButton(symbol: alwaysOnTop ? "pin.fill" : "pin", action: #selector(pinTapped))
        pin.tag = 1
        let stack = NSStackView(views: [pin, close])
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(stack)

        NSLayoutConstraint.activate([
            videoView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            videoView.topAnchor.constraint(equalTo: content.topAnchor),
            videoView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            statusLabel.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: content.centerYAnchor, constant: -10),
            hintLabel.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            hintLabel.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 6),
            hintLabel.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -24),
            overlay.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -8),
            overlay.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            overlay.widthAnchor.constraint(equalToConstant: 66),
            overlay.heightAnchor.constraint(equalToConstant: 26),
            stack.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
        ])

        window.contentView = content
        window.acceptsMouseMovedEvents = true

        content.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    private func makeOverlayButton(symbol: String, action: Selector) -> NSButton {
        let button = NSButton()
        button.bezelStyle = .circular
        button.isBordered = false
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.contentTintColor = .white
        button.imagePosition = .imageOnly
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return button
    }

    override func mouseEntered(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            overlay.animator().alphaValue = 1
        }
    }

    override func mouseExited(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            overlay.animator().alphaValue = 0
        }
    }

    @objc private func closeTapped() {
        close()
    }

    @objc private func pinTapped() {
        alwaysOnTop.toggle()
        window?.level = alwaysOnTop ? .floating : .normal
        if let button = overlay.subviews
            .compactMap({ $0 as? NSStackView })
            .flatMap({ $0.views })
            .first(where: { $0.tag == 1 }) as? NSButton {
            button.image = NSImage(
                systemSymbolName: alwaysOnTop ? "pin.fill" : "pin",
                accessibilityDescription: nil
            )
        }
    }

    /// AirPlay mode: the phone rectangle was discovered from the pixels.
    private func applyAutoCrop(_ crop: CGRect) {
        guard let window, crop.width > 40, crop.height > 40 else { return }
        hasAutoCrop = true
        statusLabel.stringValue = ""
        hintLabel.stringValue = ""
        videoView.configure(crop: crop, displaySize: source.displaySize)
        let maxHeight = (window.screen?.visibleFrame.height ?? 900) * 0.9
        let scale = min(1, maxHeight / crop.height)
        let size = NSSize(width: (crop.width * scale).rounded(), height: (crop.height * scale).rounded())
        if window.frame.size != size {
            window.setContentSize(size)
            window.center()
        }
        videoView.isHidden = false
    }

    private func apply(state: WirelessMirrorSession.State) {
        switch state {
        case .connecting:
            statusLabel.stringValue = L10n.t(.iosMirrorConnecting)
            hintLabel.stringValue = ""
            videoView.isHidden = true
        case .streaming:
            if source.isAuto && !hasAutoCrop {
                statusLabel.stringValue = L10n.t(.iosWirelessWaiting)
                hintLabel.stringValue = L10n.t(.iosWirelessHint)
                videoView.isHidden = true
            } else {
                statusLabel.stringValue = ""
                hintLabel.stringValue = ""
                videoView.isHidden = false
            }
        case .failed(let message):
            statusLabel.stringValue = L10n.t(.iosWirelessEnded)
            hintLabel.stringValue = message
            videoView.isHidden = true
        }
    }

    // MARK: - Follow the source window

    private func startTracking() {
        tracker?.invalidate()
        tracker = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshSource()
            }
        }
    }

    private func refreshSource() async {
        guard !isClosing, let window, !source.isAuto else { return }
        guard let found = await MirrorSource.findWindow() else {
            apply(state: .failed(L10n.t(.iosWirelessHint)))
            return
        }
        if found.windowID != source.windowID || found.globalFrame != source.globalFrame {
            let previousSource = source
            source = found
            // Follow the source unless the user moved our window elsewhere.
            if window.frame.equalTo(previousSource.globalFrame) {
                window.setFrame(found.globalFrame, display: true)
            }
            videoView.configure(crop: found.crop, displaySize: found.displaySize)
            if case .failed = session.stateSnapshot {
                apply(state: .streaming)
            }
        }
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        tracker?.invalidate()
        tracker = nil
        session.stop()
        if !isClosing {
            isClosing = true
            onClose?()
        }
    }
}

private final class MirrorPanel: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Draws the full display capture but clips it to the mirror window's
/// rectangle, so the window shows exactly the phone screen.
final class MirrorVideoView: NSView {
    private let displayLayer = AVSampleBufferDisplayLayer()
    private var crop: CGRect = .zero
    private var displaySize: CGSize = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerRadius = 24
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.black.cgColor
        displayLayer.videoGravity = .resize
        displayLayer.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(displayLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func enqueue(_ sampleBuffer: CMSampleBuffer) {
        if displayLayer.status == .failed {
            displayLayer.flush()
        }
        displayLayer.enqueue(sampleBuffer)
    }

    func configure(crop: CGRect, displaySize: CGSize) {
        self.crop = crop
        self.displaySize = displaySize
        layoutLayer()
    }

    override func layout() {
        super.layout()
        layoutLayer()
    }

    private func layoutLayer() {
        guard crop.width > 1, crop.height > 1,
              displaySize.width > 1, displaySize.height > 1,
              bounds.width > 1 else { return }
        let scale = bounds.width / crop.width
        let width = displaySize.width * scale
        let height = displaySize.height * scale
        // The view is not flipped: the display's top edge sits above the view's
        // top edge by the crop's offset.
        let originY = bounds.height + crop.minY * scale - height
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = CGRect(x: -crop.minX * scale, y: originY, width: width, height: height)
        CATransaction.commit()
    }
}
