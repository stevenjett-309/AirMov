import AirMovKit
import AVFoundation
import AppKit

/// A window that shows the live iPhone screen at its native resolution.
final class MirrorWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    private let device: IOSScreenDevice
    private let mirror: IOSMirrorSession
    private let previewView: MirrorPreviewView
    private let statusLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private var alwaysOnTop: Bool
    private var isClosing = false

    var onClose: (() -> Void)?

    init(device: IOSScreenDevice, alwaysOnTop: Bool) {
        self.device = device
        self.alwaysOnTop = alwaysOnTop
        self.mirror = IOSMirrorSession(deviceID: device.id)
        self.previewView = MirrorPreviewView(session: mirror.session)

        let size = Self.initialSize(for: device)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "\(device.name) — \(device.resolutionDescription)"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.backgroundColor = .black
        window.minSize = NSSize(width: 240, height: 240)
        super.init(window: window)

        window.delegate = self
        window.level = alwaysOnTop ? .floating : .normal
        setupToolbar(on: window)
        setupContent(on: window)
        window.center()

        mirror.onStateChange = { [weak self] state in
            self?.apply(state: state)
        }
        mirror.onFormatChange = { [weak self] in
            self?.updateAspectRatio()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        mirror.stop()
    }

    // MARK: - Presentation

    func present() {
        guard let window else { return }
        window.makeKeyAndOrderFront(nil)
        apply(state: .connecting)
        mirror.start()
    }

    override func close() {
        isClosing = true
        mirror.stop()
        window?.close()
    }

    private static func initialSize(for device: IOSScreenDevice) -> NSSize {
        let aspect = CGFloat(device.pixelWidth) / CGFloat(max(1, device.pixelHeight))
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        var width = CGFloat(device.pixelWidth) / scale
        var height = CGFloat(device.pixelHeight) / scale
        if let visible = NSScreen.main?.visibleFrame {
            let maxWidth = visible.width * 0.7
            let maxHeight = visible.height * 0.85
            let factor = min(1, min(maxWidth / width, maxHeight / height))
            width *= factor
            height *= factor
        }
        if !width.isFinite || !height.isFinite || width < 240 || height < 240 {
            width = 360
            height = 360 / aspect
        }
        return NSSize(width: width.rounded(), height: height.rounded())
    }

    private func updateAspectRatio() {
        guard let window, mirror.pixelWidth > 0, mirror.pixelHeight > 0 else { return }
        let aspect = NSSize(width: mirror.pixelWidth, height: mirror.pixelHeight)
        window.contentAspectRatio = aspect
        window.title = "\(device.name) — \(mirror.pixelWidth) × \(mirror.pixelHeight)"
            + (mirror.frameRate > 0 ? " · \(Int(mirror.frameRate)) fps" : "")
        if window.frame.size.width > 2000 || window.frame.size.height > 2000 {
            window.setContentSize(Self.initialSize(for: device))
        }
    }

    // MARK: - Content

    private func setupContent(on window: NSWindow) {
        let content = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.cgColor

        previewView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(previewView)

        statusLabel.stringValue = L10n.t(.iosMirrorConnecting)
        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textColor = .white
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(statusLabel)

        hintLabel.stringValue = L10n.t(.iosMirrorHint)
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = NSColor.white.withAlphaComponent(0.55)
        hintLabel.alignment = .center
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(hintLabel)

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(spinner)

        NSLayoutConstraint.activate([
            previewView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            previewView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            previewView.topAnchor.constraint(equalTo: content.topAnchor),
            previewView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            statusLabel.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: content.centerYAnchor, constant: -18),
            hintLabel.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            hintLabel.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 8),
            spinner.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: content.centerYAnchor, constant: 28),
        ])

        window.contentView = content
        previewView.previewLayer.isHidden = true
    }

    private func apply(state: IOSMirrorSession.State) {
        switch state {
        case .connecting:
            previewView.previewLayer.isHidden = true
            statusLabel.stringValue = L10n.t(.iosMirrorConnecting)
            hintLabel.stringValue = L10n.t(.iosMirrorHint)
            hintLabel.isHidden = false
            spinner.startAnimation(nil)
        case .streaming:
            previewView.previewLayer.isHidden = false
            statusLabel.stringValue = ""
            hintLabel.isHidden = true
            spinner.stopAnimation(nil)
            updateAspectRatio()
        case .disconnected:
            previewView.previewLayer.isHidden = true
            statusLabel.stringValue = L10n.t(.iosMirrorDisconnected)
            hintLabel.stringValue = L10n.t(.iosMirrorReconnectHint)
            hintLabel.isHidden = false
            spinner.stopAnimation(nil)
        case .failed(let message):
            previewView.previewLayer.isHidden = true
            statusLabel.stringValue = L10n.t(.iosMirrorFailed)
            hintLabel.stringValue = message
            hintLabel.isHidden = false
            spinner.stopAnimation(nil)
        case .idle:
            break
        }
    }

    // MARK: - Toolbar

    private enum ToolbarID {
        static let alwaysOnTop = NSToolbarItem.Identifier("airmov.mirror.top")
        static let actualSize = NSToolbarItem.Identifier("airmov.mirror.actual")
        static let fullscreen = NSToolbarItem.Identifier("airmov.mirror.fullscreen")
    }

    private func setupToolbar(on window: NSWindow) {
        let toolbar = NSToolbar(identifier: "airmov.mirror.toolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [ToolbarID.alwaysOnTop, .flexibleSpace, ToolbarID.actualSize, ToolbarID.fullscreen]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.isBordered = true
        switch itemIdentifier {
        case ToolbarID.alwaysOnTop:
            item.label = L10n.t(.iosMirrorAlwaysOnTop)
            item.image = NSImage(systemSymbolName: "pin", accessibilityDescription: nil)
            item.target = self
            item.action = #selector(toggleAlwaysOnTop)
        case ToolbarID.actualSize:
            item.label = L10n.t(.iosMirrorActualSize)
            item.image = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: nil)
            item.target = self
            item.action = #selector(actualSize)
        case ToolbarID.fullscreen:
            item.label = L10n.t(.iosMirrorFullscreen)
            item.image = NSImage(systemSymbolName: "arrow.up.forward.app", accessibilityDescription: nil)
            item.target = self
            item.action = #selector(toggleFullScreenItem)
        default:
            return nil
        }
        return item
    }

    @objc private func toggleAlwaysOnTop() {
        alwaysOnTop.toggle()
        window?.level = alwaysOnTop ? .floating : .normal
        if let item = window?.toolbar?.items.first(where: { $0.itemIdentifier == ToolbarID.alwaysOnTop }) {
            item.image = NSImage(systemSymbolName: alwaysOnTop ? "pin.fill" : "pin", accessibilityDescription: nil)
        }
    }

    @objc private func actualSize() {
        guard let window, mirror.pixelWidth > 0 else { return }
        let scale = window.backingScaleFactor
        let size = NSSize(
            width: CGFloat(mirror.pixelWidth) / scale,
            height: CGFloat(mirror.pixelHeight) / scale
        )
        if let visible = window.screen?.visibleFrame {
            let fits = size.width <= visible.width && size.height <= visible.height
            window.setContentSize(fits ? size : NSSize(width: visible.width * 0.9, height: visible.width * 0.9 * size.height / size.width))
        } else {
            window.setContentSize(size)
        }
        window.center()
    }

    @objc private func toggleFullScreenItem() {
        window?.toggleFullScreen(nil)
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        mirror.stop()
        if !isClosing {
            isClosing = true
            onClose?()
        }
    }
}

/// Hosts the AVCaptureVideoPreviewLayer so the live screen is composited by the
/// GPU at its native resolution.
final class MirrorPreviewView: NSView {
    let previewLayer: AVCaptureVideoPreviewLayer

    init(session: AVCaptureSession) {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspect
        previewLayer.backgroundColor = NSColor.black.cgColor
        super.init(frame: .zero)
        wantsLayer = true
        layer = previewLayer
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        CATransaction.commit()
    }
}
