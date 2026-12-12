import AVFoundation
import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

public enum RecorderError: LocalizedError {
    case screenPermissionRequired
    case targetUnavailable
    case noContent
    case noFrames
    case diskSpace
    case writer(String)
    case stream(String)

    public var errorDescription: String? {
        switch self {
        case .screenPermissionRequired: return L10n.t(.errorScreenPermission)
        case .targetUnavailable: return L10n.t(.errorTargetUnavailable)
        case .noContent: return L10n.t(.errorNoContent)
        case .noFrames: return L10n.t(.errorNoFrames)
        case .diskSpace: return L10n.t(.errorDiskSpace)
        case .writer(let message): return L10n.t(.errorWriter, message)
        case .stream(let message): return L10n.t(.errorStream, message)
        }
    }
}

/// High level recording state machine: permissions, countdown, ScreenCaptureKit
/// stream setup, pause/resume and post-processing.
@MainActor
public final class Recorder: ObservableObject {
    public enum Phase: Equatable {
        case idle
        case preparing
        case countdown(Int)
        case recording
        case paused
        case stopping

        public var isActive: Bool {
            if case .idle = self { return false }
            return true
        }

        public var isCapturing: Bool {
            switch self {
            case .recording, .paused: return true
            default: return false
            }
        }
    }

    @Published public private(set) var phase: Phase = .idle
    @Published public private(set) var elapsed: TimeInterval = 0
    @Published public private(set) var notice: String?
    @Published public private(set) var isFinalizing = false

    public var onFinished: ((RecordingResult) -> Void)?
    public var onFailed: ((Error) -> Void)?
    public var onCancelled: (() -> Void)?

    private var pipeline: CapturePipeline?
    private var startTask: Task<Void, Never>?
    private var finishTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var startedAt: Date?
    private var pausedTotal: TimeInterval = 0
    private var pausedAt: Date?
    private var cancelRequested = false
    private var lastRequest: CaptureRequest?
    private var lastOptions: RecordingOptions?
    private var microphoneFallbackAttempted = false

    public init() {}

    public var isCapturing: Bool { phase.isCapturing }

    // MARK: - Starting

    public func start(_ request: CaptureRequest, options: RecordingOptions) {
        guard phase == .idle else { return }
        cancelRequested = false
        phase = .preparing
        notice = nil
        microphoneFallbackAttempted = false
        lastRequest = request
        lastOptions = options
        startTask?.cancel()
        startTask = Task { [weak self] in
            await self?.performStart(request: request, options: options)
        }
    }

    private func performStart(request: CaptureRequest, options: RecordingOptions) async {
        var options = options

        // Screen recording permission is mandatory.
        guard Permissions.screenRecording.isGranted else {
            Permissions.requestScreenRecording()
            fail(RecorderError.screenPermissionRequired)
            return
        }

        // Microphone permission is optional: fall back to system audio only.
        if options.microphone && Permissions.microphone != .granted {
            if Permissions.microphone == .notDetermined {
                let granted = await Permissions.requestMicrophone()
                if !granted {
                    options.microphone = false
                    notice = L10n.t(.errorMicPermission)
                }
            } else {
                options.microphone = false
                notice = L10n.t(.errorMicPermission)
            }
        }

        if options.microphone, AVCaptureDevice.default(for: .audio) == nil,
           MicrophoneDevice.availableDevices().isEmpty {
            Log.error("No microphone is available; recording system audio only")
            options.microphone = false
            notice = L10n.t(.noticeMicFallback)
        }

        // A saved device can disappear between settings and recording; SCK
        // fails to start when it is handed a stale microphone UID.
        if options.microphone, let deviceID = options.microphoneDeviceID,
           !MicrophoneDevice.availableDevices().contains(where: { $0.id == deviceID }) {
            Log.error("Microphone \(deviceID) is gone; using the system default")
            options.microphoneDeviceID = nil
        }

        // Countdown.
        if options.countdown > 0 {
            for tick in stride(from: options.countdown, through: 1, by: -1) {
                if cancelRequested { return }
                phase = .countdown(tick)
                do {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                } catch {
                    phase = .idle
                    return
                }
            }
        }
        if cancelRequested { return }

        do {
            try FileManager.default.createDirectory(at: options.saveDirectory, withIntermediateDirectories: true)
            if let capacity = RecordingOutput.availableCapacity(at: options.saveDirectory), capacity < 2_000_000_000 {
                throw RecorderError.diskSpace
            }
            let content = try await SCShareableContent.current
            let filter = try makeFilter(for: request, content: content)
            let configuration = makeConfiguration(filter: filter, request: request, options: options)
            let size = Self.outputSize(filter: filter, request: request, maxHeight: options.resolution.maxHeight)
            let outputURL = RecordingOutput.makeURL(in: options.saveDirectory)

            let pipelineOptions = CapturePipeline.Options(
                outputURL: outputURL,
                codec: options.codec.codecType,
                width: size.width,
                height: size.height,
                frameRate: options.frameRate,
                systemAudio: options.systemAudio,
                microphone: options.microphone
            )

            let pipeline = CapturePipeline()
            pipeline.onUnexpectedStop = { [weak self] result, error in
                self?.handleUnexpectedStop(result: result, error: error)
            }
            self.pipeline = pipeline
            try await startPipeline(pipeline, filter: filter, configuration: configuration, options: pipelineOptions)

            if cancelRequested {
                pipeline.cancel()
                self.pipeline = nil
                phase = .idle
                elapsed = 0
                onCancelled?()
                return
            }
            startedAt = Date()
            pausedTotal = 0
            pausedAt = nil
            elapsed = 0
            phase = .recording
            startTicker()
        } catch {
            self.pipeline = nil
            if options.microphone, !microphoneFallbackAttempted, !cancelRequested {
                Log.error("Capture start failed with the microphone: \(error.localizedDescription)")
                microphoneFallbackAttempted = true
                var fallback = options
                fallback.microphone = false
                fallback.countdown = 0
                lastOptions = fallback
                notice = L10n.t(.noticeMicFallback)
                await performStart(request: request, options: fallback)
                return
            }
            fail(Self.map(error))
        }
    }

    private func startPipeline(
        _ pipeline: CapturePipeline,
        filter: SCContentFilter,
        configuration: SCStreamConfiguration,
        options: CapturePipeline.Options
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pipeline.start(filter: filter, configuration: configuration, options: options) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    // MARK: - Stopping

    public func stop() {
        switch phase {
        case .idle, .stopping:
            return
        case .preparing, .countdown:
            cancelRequested = true
            startTask?.cancel()
            startTask = nil
            phase = .idle
            elapsed = 0
            onCancelled?()
        case .recording, .paused:
            finishTask?.cancel()
            finishTask = Task { [weak self] in
                await self?.finishRecording()
            }
        }
    }

    private func finishRecording() async {
        guard let pipeline else {
            phase = .idle
            return
        }
        phase = .stopping
        isFinalizing = true
        tickTask?.cancel()
        tickTask = nil
        updateElapsed()
        let duration = elapsed

        let result: Result<URL, Error> = await withCheckedContinuation { continuation in
            pipeline.stop { result in
                continuation.resume(returning: result)
            }
        }
        self.pipeline = nil
        isFinalizing = false
        phase = .idle
        elapsed = 0
        startedAt = nil
        pausedTotal = 0
        pausedAt = nil

        switch result {
        case .success(let url):
            let recording = await RecordingResult.load(url: url, fallbackDuration: duration)
            if recording.fileSize > 0 {
                onFinished?(recording)
            } else {
                try? FileManager.default.removeItem(at: url)
                onFailed?(RecorderError.noFrames)
            }
        case .failure(let error):
            onFailed?(Self.map(error))
        }
    }

    // MARK: - Pause / resume

    public func togglePause() {
        switch phase {
        case .recording:
            pausedAt = Date()
            updateElapsed()
            pipeline?.pause()
            phase = .paused
        case .paused:
            if let pausedAt {
                pausedTotal += Date().timeIntervalSince(pausedAt)
            }
            self.pausedAt = nil
            pipeline?.resume()
            phase = .recording
            updateElapsed()
        default:
            break
        }
    }

    // MARK: - Helpers

    private func startTicker() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let self, !Task.isCancelled else { return }
                self.updateElapsed()
            }
        }
    }

    private func updateElapsed() {
        guard let startedAt else {
            elapsed = 0
            return
        }
        if let pausedAt {
            elapsed = max(0, pausedAt.timeIntervalSince(startedAt) - pausedTotal)
        } else {
            elapsed = max(0, Date().timeIntervalSince(startedAt) - pausedTotal)
        }
    }

    private func fail(_ error: Error) {
        startTask = nil
        tickTask?.cancel()
        tickTask = nil
        phase = .idle
        elapsed = 0
        startedAt = nil
        isFinalizing = false
        onFailed?(error)
    }

    private func handleUnexpectedStop(result: Result<URL, Error>, error: Error) {
        let duration = elapsed

        // ScreenCaptureKit aborts almost immediately when the microphone stream
        // is rejected (permission changed while running, device unplugged...).
        // A recording without the microphone is far better than no recording,
        // so retry once while keeping the stream error out of the user's way.
        if let options = lastOptions, options.microphone,
           !microphoneFallbackAttempted, !cancelRequested, duration < 2.0,
           let request = lastRequest {
            Log.error("Capture stopped early with the microphone (\(error.localizedDescription)); retrying without it")
            microphoneFallbackAttempted = true
            var fallback = options
            fallback.microphone = false
            fallback.countdown = 0
            lastOptions = fallback
            pipeline = nil
            tickTask?.cancel()
            tickTask = nil
            startedAt = nil
            isFinalizing = false
            elapsed = 0
            notice = L10n.t(.noticeMicFallback)
            phase = .preparing
            startTask?.cancel()
            startTask = Task { [weak self] in
                await self?.performStart(request: request, options: fallback)
            }
            return
        }
        pipeline = nil
        tickTask?.cancel()
        tickTask = nil
        phase = .idle
        elapsed = 0
        startedAt = nil
        isFinalizing = false

        switch result {
        case .success(let url):
            Task { [weak self] in
                let recording = await RecordingResult.load(url: url, fallbackDuration: duration)
                self?.onFinished?(recording)
            }
        case .failure:
            break
        }
        onFailed?(Self.map(error))
    }

    private static func map(_ error: Error) -> Error {
        if let recorderError = error as? RecorderError { return recorderError }
        if let writerError = error as? MediaWriterError { return writerError }
        if let pipelineError = error as? CapturePipelineError {
            if case .noFrames = pipelineError { return RecorderError.noFrames }
            return pipelineError
        }
        let nsError = error as NSError
        if nsError.domain == SCStreamErrorDomain {
            switch nsError.code {
            case -3801:
                return RecorderError.screenPermissionRequired
            case -3818, -3820:
                return RecorderError.stream(nsError.localizedDescription)
            default:
                return RecorderError.stream(nsError.localizedDescription)
            }
        }
        return error
    }

    // MARK: - ScreenCaptureKit configuration

    private func makeFilter(for request: CaptureRequest, content: SCShareableContent) throws -> SCContentFilter {
        switch request.kind {
        case .window(let windowID):
            guard let window = content.windows.first(where: { $0.windowID == windowID }) else {
                throw RecorderError.targetUnavailable
            }
            return SCContentFilter(desktopIndependentWindow: window)
        case .display(let displayID), .area(let displayID, _):
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                throw RecorderError.targetUnavailable
            }
            let ownBundleID = Bundle.main.bundleIdentifier
            let excluded = content.applications.filter { $0.bundleIdentifier == ownBundleID }
            return SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        }
    }

    private func makeConfiguration(
        filter: SCContentFilter,
        request: CaptureRequest,
        options: RecordingOptions
    ) -> SCStreamConfiguration {
        let size = Self.outputSize(filter: filter, request: request, maxHeight: options.resolution.maxHeight)
        let configuration = SCStreamConfiguration()
        configuration.width = size.width
        configuration.height = size.height
        configuration.minimumFrameInterval = CMTime(
            value: 1,
            timescale: CMTimeScale(max(1, options.frameRate))
        )
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.queueDepth = 6
        configuration.showsCursor = options.showsCursor
        configuration.showMouseClicks = options.showMouseClicks
        configuration.scalesToFit = false
        configuration.captureResolution = .best
        // Microphone capture rides on the audio pipeline, so audio capture is
        // enabled even when only the microphone track is mixed in.
        configuration.capturesAudio = options.systemAudio || options.microphone
        configuration.sampleRate = Int(AudioFormatSpec.sampleRate)
        configuration.channelCount = AudioFormatSpec.channelCount
        configuration.excludesCurrentProcessAudio = true
        configuration.captureMicrophone = options.microphone
        if options.microphone, let deviceID = options.microphoneDeviceID {
            configuration.microphoneCaptureDeviceID = deviceID
        }
        if let rect = request.areaRect {
            configuration.sourceRect = rect
        }
        return configuration
    }

    static func outputSize(
        filter: SCContentFilter,
        request: CaptureRequest,
        maxHeight: Int?
    ) -> (width: Int, height: Int) {
        let scale = filter.pointPixelScale > 0 ? CGFloat(filter.pointPixelScale) : 2
        let base = request.areaRect ?? filter.contentRect
        var width = Double(base.width * scale)
        var height = Double(base.height * scale)
        if width < 2 || height < 2 {
            width = 1920
            height = 1080
        }
        if let maxHeight, height > Double(maxHeight) {
            let factor = Double(maxHeight) / height
            width *= factor
            height = Double(maxHeight)
        }
        func even(_ value: Double) -> Int {
            max(2, Int(value.rounded()) & ~1)
        }
        return (even(width), even(height))
    }
}
