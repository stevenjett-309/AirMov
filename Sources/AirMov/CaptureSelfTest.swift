import AirMovKit
import AVFoundation
import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// A self contained end-to-end check of the ScreenCaptureKit path.
///
/// It captures a 64x64 region in the top-right corner of the main display plus
/// the system audio, plays a short test tone from a helper process, verifies
/// that the resulting movie contains both a video and an audio track and that
/// the audio is not silent, then deletes the file.
enum CaptureSelfTest {
    static func run(seconds: Double, keepFile: Bool, audio: Bool, codec: AVVideoCodecType, stress: Bool = false, microphone: Bool = false) -> Int32 {
        print("AirMov capture self-test")
        print("  duration:       \(String(format: "%.1f", seconds))s")
        print("  region:         64x64 pt (top-right of the main display)")
        print("  system audio:   \(audio ? "on" : "off")")
        print("  microphone:     \(microphone ? "on" : "off")")
        print("  codec:          \(codec.rawValue)")

        guard Permissions.screenRecording.isGranted else {
            print("  result:         SKIPPED (no screen recording permission)")
            return 2
        }

        guard let content = waitFor({ try await SCShareableContent.current }) else {
            print("  result:         FAILED to read shareable content")
            return 2
        }
        guard let display = content.displays.first else {
            print("  result:         FAILED (no display)")
            return 2
        }

        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let scale = max(1, filter.pointPixelScale)
        let pixelSize = Int(64 * scale)
        // --stress mimics a full Retina display: a tiny source region is scaled
        // into a 4K frame so the video encoder works as hard as it does in a
        // real 4K recording, while the captured pixels stay harmless.
        let outputWidth = stress ? 3840 : pixelSize
        let outputHeight = stress ? 2160 : pixelSize
        let configuration = SCStreamConfiguration()
        configuration.width = outputWidth
        configuration.height = outputHeight
        configuration.scalesToFit = true
        configuration.sourceRect = CGRect(
            x: max(0, display.frame.width - 64),
            y: 0,
            width: 64,
            height: 64
        )
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false
        configuration.capturesAudio = audio || microphone
        configuration.sampleRate = Int(AudioFormatSpec.sampleRate)
        configuration.channelCount = AudioFormatSpec.channelCount
        configuration.excludesCurrentProcessAudio = true
        configuration.captureMicrophone = microphone

        // Under --stress a tiny animated noise window is placed inside the
        // captured corner. Upscaled to 4K it keeps the video encoder as busy as
        // a real Retina desktop, without capturing any of the user's content.
        var noise: NoiseWindow?
        if stress {
            noise = NoiseWindow.place(atTopRightOf: display, screen: NSScreen.main)
            noise?.start()
        }
        defer { noise?.stop() }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("airmov-selftest-\(UUID().uuidString).mp4")
        let pipeline = CapturePipeline()
        let options = CapturePipeline.Options(
            outputURL: outputURL,
            codec: codec,
            width: outputWidth,
            height: outputHeight,
            frameRate: stress ? 60 : 30,
            systemAudio: audio,
            microphone: microphone
        )

        var startError: Error?
        let startSemaphore = DispatchSemaphore(value: 0)
        pipeline.start(filter: filter, configuration: configuration, options: options) { error in
            startError = error
            startSemaphore.signal()
        }
        waitForSignal(startSemaphore, timeout: 10)
        if let startError {
            print("  result:         FAILED to start capture: \(startError.localizedDescription)")
            return 1
        }

        let toneURL = try? makeTone(seconds: seconds + 1)
        var player: Process?
        if let toneURL {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
            process.arguments = [toneURL.path]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            player = process
        }

        pumpRunLoop(for: seconds)
        let result = stopPipeline(pipeline)
        let stats = pipeline.audioStats()
        print("  audio stats:    cursor=\(stats.cursorFrames) end=\(stats.availableEndFrames) stale=\(stats.staleFrames) silence=\(stats.silenceFrames) rejected=\(stats.rejectedAppends) appended=\(stats.appendedSamples)")
        print("  video stats:    frames=\(stats.videoFrames) dropped=\(stats.droppedVideoFrames)")
        player?.terminate()
        if let toneURL { try? FileManager.default.removeItem(at: toneURL) }

        switch result {
        case .failure(let error):
            print("  result:         FAILED to finish: \(error.localizedDescription)")
            return 1
        case .success(let url):
            let report = inspect(url: url)
            print("  file:           \(url.lastPathComponent)")
            print("  duration:       \(String(format: "%.2f", report.duration))s")
            print("  video track:    \(report.hasVideo ? "yes" : "NO") (\(report.width)x\(report.height))")
            print("  audio track:    \(report.hasAudio ? "yes" : "NO")")
            print("  audio peak:     \(String(format: "%.4f", report.audioPeak))")
            print("  audio coverage: \(String(format: "%.1f", report.audioCoverage * 100))%")
            if keepFile {
                print("  kept:           \(url.path)")
            } else {
                try? FileManager.default.removeItem(at: url)
            }
            let ok = report.hasVideo
                && report.duration > 0.5
                && (!audio || (report.hasAudio && report.audioPeak > 0.01 && report.audioCoverage > 0.75))
            print("  result:         \(ok ? "PASS" : "FAIL")")
            return ok ? 0 : 1
        }
    }

    // MARK: - Main run loop helpers

    private static func pumpRunLoop(for seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
    }

    @discardableResult
    private static func waitForSignal(_ semaphore: DispatchSemaphore, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while semaphore.wait(timeout: .now()) == .timedOut {
            if Date() > deadline { return false }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        return true
    }

    private static func waitFor<T>(_ body: @escaping () async throws -> T) -> T? {
        let semaphore = DispatchSemaphore(value: 0)
        var value: T?
        Task {
            value = try? await body()
            semaphore.signal()
        }
        _ = waitForSignal(semaphore, timeout: 15)
        return value
    }

    private static func stopPipeline(_ pipeline: CapturePipeline) -> Result<URL, Error> {
        var result: Result<URL, Error>?
        let semaphore = DispatchSemaphore(value: 0)
        pipeline.stop { value in
            result = value
            semaphore.signal()
        }
        _ = waitForSignal(semaphore, timeout: 20)
        return result ?? .failure(CapturePipelineError.notRunning)
    }

    private struct Report {
        var duration: Double = 0
        var hasVideo = false
        var hasAudio = false
        var width = 0
        var height = 0
        var audioPeak: Float = 0
        var audioCoverage: Double = 0
    }

    private static func inspect(url: URL) -> Report {
        var report = Report()
        let asset = AVURLAsset(url: url)
        if let duration = waitFor({ try await asset.load(.duration) }) {
            report.duration = duration.seconds
        }
        guard let tracks = waitFor({ try await asset.load(.tracks) }) else { return report }
        if let video = tracks.first(where: { $0.mediaType == .video }) {
            report.hasVideo = true
            if let size = waitFor({ try await video.load(.naturalSize) }) {
                report.width = Int(size.width)
                report.height = Int(size.height)
            }
        }
        if let audio = tracks.first(where: { $0.mediaType == .audio }) {
            report.hasAudio = true
            let analysis = (try? analyzeAudio(of: asset, track: audio)) ?? (0, 0)
            report.audioPeak = analysis.0
            report.audioCoverage = analysis.1
        }
        return report
    }

    /// Returns the peak amplitude and the fraction of 10 ms windows that carry
    /// signal (i.e. how much of the timeline actually has audio).
    private static func analyzeAudio(of asset: AVURLAsset, track: AVAssetTrack) throws -> (peak: Float, coverage: Double) {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        reader.add(output)
        guard reader.startReading() else { return (0, 0) }
        var peak: Float = 0
        var windowSum: Double = 0
        var windowCount = 0
        var loudWindows = 0
        var peakSamples = 0
        while let sampleBuffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            var lengthAtOffset = 0
            var totalLength = 0
            var pointer: UnsafeMutablePointer<Int8>?
            guard CMBlockBufferGetDataPointer(
                block,
                atOffset: 0,
                lengthAtOffsetOut: &lengthAtOffset,
                totalLengthOut: &totalLength,
                dataPointerOut: &pointer
            ) == noErr, let pointer else { continue }
            let count = totalLength / MemoryLayout<Float>.size
            pointer.withMemoryRebound(to: Float.self, capacity: count) { floats in
                var index = 0
                while index < count {
                    let value = floats[index]
                    peak = max(peak, abs(value))
                    windowSum += Double(value * value)
                    peakSamples += 1
                    if peakSamples == 960 { // 10 ms at 48 kHz
                        let rms = (windowSum / 960).squareRoot()
                        if rms > 0.002 { loudWindows += 1 }
                        windowCount += 1
                        windowSum = 0
                        peakSamples = 0
                    }
                    index += 1
                }
            }
        }
        let coverage = windowCount > 0 ? Double(loudWindows) / Double(windowCount) : 0
        return (peak, coverage)
    }

    private static func makeTone(seconds: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("airmov-tone-\(UUID().uuidString).wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frames = AVAudioFrameCount(seconds * 48_000)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channels = buffer.floatChannelData else { return url }
        buffer.frameLength = frames
        for frame in 0..<Int(frames) {
            let phase = Double(frame) / 48_000.0 * 1_000.0 * 2.0 * Double.pi
            let value = Float(sin(phase) * 0.3)
            channels[0][frame] = value
            channels[1][frame] = value
        }
        try file.write(from: buffer)
        return url
    }
}

/// A 64x64 borderless window that paints animated noise so a 4K stress test has
/// real entropy to encode.
private final class NoiseWindow {
    private var window: NSWindow?
    private var timer: Timer?
    private let view = NoiseView(frame: NSRect(x: 0, y: 0, width: 64, height: 64))

    static func place(atTopRightOf display: SCDisplay, screen: NSScreen?) -> NoiseWindow {
        let window = NoiseWindow()
        guard let screen else { return window }
        let frame = NSRect(
            x: screen.frame.maxX - 64,
            y: screen.frame.maxY - 64,
            width: 64,
            height: 64
        )
        let panel = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = true
        panel.backgroundColor = .black
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        panel.sharingType = .readOnly
        panel.isReleasedWhenClosed = false
        panel.contentView = window.view
        panel.orderFrontRegardless()
        window.window = panel
        return window
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.view.needsDisplay = true
        }
        RunLoop.current.add(timer!, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
    }
}

private final class NoiseView: NSView {
    private var rng = SystemRandomNumberGenerator()

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let size = 8
        for y in stride(from: 0, to: Int(bounds.height), by: size) {
            for x in stride(from: 0, to: Int(bounds.width), by: size) {
                let v = CGFloat(Double.random(in: 0...1))
                context.setFillColor(red: v, green: 1 - v, blue: v * 0.5, alpha: 1)
                context.fill(CGRect(x: x, y: y, width: size, height: size))
            }
        }
    }
}
