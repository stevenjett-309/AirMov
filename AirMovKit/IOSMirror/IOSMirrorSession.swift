import AVFoundation
import CoreMedia
import Foundation

/// Owns the AVCaptureSession that mirrors an iOS device screen.
///
/// The session is driven on a background queue; the preview layer is attached
/// by the UI on the main thread.
public final class IOSMirrorSession: NSObject {
    public enum State: Equatable {
        case idle
        case connecting
        case streaming
        case disconnected
        case failed(String)

        public var isLive: Bool { self == .streaming }
    }

    public let deviceID: String
    public let session = AVCaptureSession()
    public private(set) var state: State = .idle
    public private(set) var pixelWidth: Int = 0
    public private(set) var pixelHeight: Int = 0
    public private(set) var frameRate: Double = 0

    public var onStateChange: ((State) -> Void)?
    public var onFormatChange: (() -> Void)?

    private let queue = DispatchQueue(label: "com.airmov.iosmirror.session", qos: .userInitiated)
    private var device: AVCaptureDevice?
    private var disconnectObserver: NSObjectProtocol?
    private var runtimeObserver: NSObjectProtocol?
    private var isStopping = false

    public init(deviceID: String) {
        self.deviceID = deviceID
        super.init()
    }

    deinit {
        if let disconnectObserver { NotificationCenter.default.removeObserver(disconnectObserver) }
        if let runtimeObserver { NotificationCenter.default.removeObserver(runtimeObserver) }
    }

    public func start() {
        queue.async { [weak self] in
            self?.startOnQueue()
        }
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self, !self.isStopping else { return }
            self.isStopping = true
            if self.session.isRunning {
                self.session.stopRunning()
            }
            for input in self.session.inputs {
                self.session.removeInput(input)
            }
            self.setState(.idle)
        }
    }

    // MARK: - Setup

    private func startOnQueue() {
        guard let device = AVCaptureDevice(uniqueID: deviceID) else {
            setState(.failed(L10n.t(.errorTargetUnavailable)))
            return
        }
        self.device = device
        setState(.connecting)
        observeDisconnect(for: device)

        do {
            let input = try AVCaptureDeviceInput(device: device)
            session.beginConfiguration()
            guard session.canAddInput(input) else {
                session.commitConfiguration()
                setState(.failed(L10n.t(.iosMirrorFailed)))
                return
            }
            session.addInput(input)

            if let format = IOSScreenCapture.bestFormat(for: device) {
                apply(format: format, to: device)
            } else {
                let dimensions = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
                pixelWidth = Int(dimensions.width)
                pixelHeight = Int(dimensions.height)
            }
            session.commitConfiguration()

            session.startRunning()
            if session.isRunning {
                setState(.streaming)
                DispatchQueue.main.async { [weak self] in self?.onFormatChange?() }
            } else {
                setState(.failed(L10n.t(.iosMirrorFailed)))
            }
        } catch {
            session.commitConfiguration()
            Log.error("iOS mirror failed: \(error.localizedDescription)")
            setState(.failed(error.localizedDescription))
        }
    }

    private func apply(format: AVCaptureDevice.Format, to device: AVCaptureDevice) {
        let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        let maxFPS = format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 30
        let targetFPS = min(60, maxFPS)
        do {
            try device.lockForConfiguration()
            device.activeFormat = format
            if maxFPS >= 1 {
                let duration = CMTime(value: 1, timescale: CMTimeScale(max(1, targetFPS.rounded())))
                // Some screen capture devices only support one fixed rate.
                device.activeVideoMinFrameDuration = duration
                device.activeVideoMaxFrameDuration = duration
            }
            device.unlockForConfiguration()
            pixelWidth = Int(dimensions.width)
            pixelHeight = Int(dimensions.height)
            frameRate = targetFPS
        } catch {
            pixelWidth = Int(dimensions.width)
            pixelHeight = Int(dimensions.height)
            frameRate = maxFPS
            Log.error("Unable to configure the iOS capture format: \(error.localizedDescription)")
        }
    }

    // MARK: - Notifications

    private func observeDisconnect(for device: AVCaptureDevice) {
        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .AVCaptureDeviceWasDisconnected,
            object: device,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Log.info("iOS device disconnected: \(device.localizedName)")
            self.queue.async { self.setState(.disconnected) }
        }
        runtimeObserver = NotificationCenter.default.addObserver(
            forName: .AVCaptureSessionRuntimeError,
            object: session,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
            Log.error("iOS mirror runtime error: \(error?.localizedDescription ?? "unknown")")
            self.queue.async {
                // -11819 = AVErrorMediaServicesWereReset: the device is still
                // there, the session just needs a restart.
                if let error, error.code != -11819 {
                    self.setState(.failed(error.localizedDescription))
                }
            }
        }
    }

    private func setState(_ newState: State) {
        state = newState
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.onStateChange?(newState)
        }
    }
}
