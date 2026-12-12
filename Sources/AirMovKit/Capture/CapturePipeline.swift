import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

public enum CapturePipelineError: LocalizedError {
    case notRunning
    case noFrames

    public var errorDescription: String? {
        switch self {
        case .notRunning: return L10n.t(.errorUnknown)
        case .noFrames: return L10n.t(.errorNoFrames)
        }
    }
}

/// Owns the ScreenCaptureKit stream, the asset writer and the audio mixer.
///
/// Video frames are handled on a capture queue; audio runs on its own queue so
/// that a busy 4K video encoder can never delay the audio mix. The two paths
/// only share the thread safe CaptureTimeline.
public final class CapturePipeline: NSObject {
    public struct Options {
        public var outputURL: URL
        public var codec: AVVideoCodecType
        public var width: Int
        public var height: Int
        public var frameRate: Int
        public var systemAudio: Bool
        public var microphone: Bool

        public init(
            outputURL: URL,
            codec: AVVideoCodecType,
            width: Int,
            height: Int,
            frameRate: Int,
            systemAudio: Bool,
            microphone: Bool
        ) {
            self.outputURL = outputURL
            self.codec = codec
            self.width = width
            self.height = height
            self.frameRate = frameRate
            self.systemAudio = systemAudio
            self.microphone = microphone
        }
    }

    public struct AudioStats {
        public var cursorFrames: Int64 = 0
        public var availableEndFrames: Int64 = 0
        public var staleFrames: Int64 = 0
        public var silenceFrames: Int64 = 0
        public var rejectedAppends: Int = 0
        public var appendedSamples: Int64 = 0
        public var videoFrames: Int = 0
        public var droppedVideoFrames: Int = 0
    }

    private let queue = DispatchQueue(label: "com.airmov.recorder.capture", qos: .userInitiated)
    private let audioQueue = DispatchQueue(label: "com.airmov.recorder.audio", qos: .userInitiated)
    private let timeline = CaptureTimeline()

    private var stream: SCStream?
    private var writer: MediaWriter?
    private var mixer: AudioMixer?
    private var audioTimer: DispatchSourceTimer?
    private var clock: CMClock = CMClockGetHostTimeClock()

    private var videoFrameInterval: CMTime = CMTime(value: 1, timescale: 60)
    private var lastVideoPTS: CMTime = .invalid
    private var stopElapsed: TimeInterval = 0
    private var isRunning = false
    private var isStopping = false
    private var lastAudioLogTime = Date.distantPast
    private var startedWallClock = Date()

    public var onUnexpectedStop: ((Result<URL, Error>, Error) -> Void)?
    public private(set) var recordedDuration: TimeInterval = 0

    public override init() {
        super.init()
    }

    // MARK: - Lifecycle

    public func start(
        filter: SCContentFilter,
        configuration: SCStreamConfiguration,
        options: Options,
        completion: @escaping (Error?) -> Void
    ) {
        queue.async { [self] in
            do {
                let writer = try MediaWriter(
                    url: options.outputURL,
                    codec: options.codec,
                    width: options.width,
                    height: options.height,
                    frameRate: options.frameRate,
                    audioEnabled: options.systemAudio || options.microphone
                )
                try writer.start()
                self.writer = writer
                self.videoFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, options.frameRate)))

                let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                if options.systemAudio {
                    try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
                }
                if options.microphone {
                    try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: audioQueue)
                }
                if options.systemAudio || options.microphone {
                    self.mixer = AudioMixer(systemAudio: options.systemAudio, microphone: options.microphone)
                }
                self.stream = stream
                if let synchronizationClock = stream.synchronizationClock {
                    self.clock = synchronizationClock
                }

                stream.startCapture { error in
                    self.queue.async {
                        if let error {
                            self.abort(error)
                            completion(error)
                        } else {
                            self.isRunning = true
                            self.startedWallClock = Date()
                            self.startAudioTimer()
                            completion(nil)
                        }
                    }
                }
            } catch {
                self.writer?.cancel()
                self.writer = nil
                completion(error)
            }
        }
    }

    public func pause() {
        let now = CMClockGetTime(clock)
        timeline.pause(at: now)
        audioQueue.async { [self] in
            guard mixer != nil else { return }
            flushAudio(upTo: timeline.elapsed(at: now))
        }
    }

    public func resume() {
        timeline.resume(at: CMClockGetTime(clock))
    }

    /// Abandons the recording without producing a file.
    public func cancel() {
        queue.async { [self] in
            guard !isStopping else { return }
            isStopping = true
            stopAudioTimer()
            stream?.stopCapture { _ in }
            stream = nil
            writer?.cancel()
            writer = nil
            isRunning = false
        }
    }

    public func stop(completion: @escaping (Result<URL, Error>) -> Void) {
        queue.async { [self] in
            guard !isStopping else { return }
            isStopping = true
            stopElapsed = timeline.elapsed(at: CMClockGetTime(clock))
            stopAudioTimer()

            let finish: () -> Void = { [self] in
                audioQueue.sync { flushAudio(upTo: stopElapsed) }
                finishWriting { result in
                    DispatchQueue.main.async { completion(result) }
                }
            }
            if let stream {
                stream.stopCapture { _ in
                    self.queue.async(execute: finish)
                }
            } else {
                finish()
            }
        }
    }

    private func stopAudioTimer() {
        audioTimer?.cancel()
        audioTimer = nil
    }

    // MARK: - Video

    private func handleVideo(_ sampleBuffer: CMSampleBuffer) {
        guard isRunning, !isStopping, !timeline.isPaused, let writer else { return }
        if let statusNumber = CMGetAttachment(
            sampleBuffer,
            key: SCStreamFrameInfo.status.rawValue as CFString,
            attachmentModeOut: nil
        ) as? NSNumber,
           let status = SCFrameStatus(rawValue: statusNumber.intValue),
           status != .complete, status != .started {
            return
        }
        // ScreenCaptureKit's first frame can be a status-only buffer: it has a
        // valid format but no pixel data. Appending it makes the movie writer
        // fail with kFigAssetWriterError_NoSampleMediaData (-16122) and every
        // later append is refused, so such buffers must be skipped.
        guard CMSampleBufferGetNumSamples(sampleBuffer) > 0,
              CMSampleBufferGetImageBuffer(sampleBuffer) != nil
        else { return }
        let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard presentationTime.isValid else { return }
        timeline.setAnchorIfNeeded(presentationTime)
        let anchor = timeline.anchor
        guard anchor.isValid else { return }

        let elapsed = max(0, CMTimeGetSeconds(CMTimeSubtract(presentationTime, anchor)) - timeline.pausedDuration)
        var retimedPTS = CMTime(seconds: elapsed, preferredTimescale: 600)
        if lastVideoPTS.isValid && retimedPTS <= lastVideoPTS {
            retimedPTS = lastVideoPTS + videoFrameInterval
        }
        lastVideoPTS = retimedPTS
        guard let retimed = Self.retimed(
            sampleBuffer,
            presentationTime: retimedPTS,
            duration: videoFrameInterval
        ) else { return }
        writer.appendVideo(retimed)
    }

    // MARK: - Audio

    private func handleAudio(_ sampleBuffer: CMSampleBuffer, source: AudioMixer.Source) {
        guard isRunning, !isStopping, !timeline.isPaused, let mixer else { return }
        let anchor = timeline.anchor
        guard anchor.isValid else { return }
        mixer.append(sampleBuffer, source: source, anchor: anchor)
        if ProcessInfo.processInfo.environment["AIRMOV_AUDIO_DEBUG"] != nil {
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let rel = CMTimeGetSeconds(CMTimeSubtract(pts, anchor))
            let frames = CMSampleBufferGetNumSamples(sampleBuffer)
            print(String(format: "[sck-audio] t=%.1fms rel=%.1fms frames=%d", Date().timeIntervalSince(startedWallClock) * 1000, rel * 1000, frames))
        }
    }

    private func startAudioTimer() {
        guard mixer != nil, audioTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: audioQueue)
        timer.schedule(deadline: .now() + 0.02, repeating: 0.02, leeway: .milliseconds(4))
        timer.setEventHandler { [weak self] in
            self?.pumpAudio()
        }
        timer.resume()
        audioTimer = timer
    }

    /// Emits every frame the mixer already holds, never more.
    ///
    /// Audio data is never discarded just because it arrived later than the
    /// wall clock: the pump only advances up to the end of the buffered data.
    /// That keeps the mix intact even when the audio path is momentarily busy.
    private func pumpAudio() {
        guard isRunning, !isStopping, !timeline.isPaused else { return }
        guard let mixer, let writer, let audioInput = writer.audioInput else { return }
        guard audioInput.isReadyForMoreMediaData else { return }
        let elapsedFrames = Int64(timeline.elapsed(at: CMClockGetTime(clock)) * AudioFormatSpec.sampleRate)
        guard elapsedFrames > 0 else { return }
        let availableEnd = mixer.availableEnd ?? 0
        let target = min(elapsedFrames, availableEnd)
        if ProcessInfo.processInfo.environment["AIRMOV_AUDIO_DEBUG"] != nil,
           Date().timeIntervalSince(lastAudioLogTime) > 0.25 {
            lastAudioLogTime = Date()
            print("[pump] elapsed=\(elapsedFrames) cursor=\(mixer.cursor) end=\(availableEnd) stale=\(mixer.staleFramesDropped) silence=\(mixer.silenceFramesInserted) rejected=\(writer.audioRejectedCount)")
        }
        var produced = 0
        while audioInput.isReadyForMoreMediaData, mixer.cursor < target, produced < 24 {
            let count = Int(min(Int64(AudioFormatSpec.framesPerChunk), target - mixer.cursor))
            let start = mixer.cursor
            let samples = mixer.render(frames: count)
            guard let sampleBuffer = AudioSampleBufferFactory.make(samples: samples, startFrame: start) else { break }
            writer.appendAudio(sampleBuffer)
            produced += 1
        }
    }

    /// Writes the tail of the mix and pads the track with silence up to the
    /// recording duration so the audio track always matches the video.
    private func flushAudio(upTo duration: TimeInterval) {
        guard let mixer, let writer, let audioInput = writer.audioInput else { return }
        let targetFrames = max(0, Int64(duration * AudioFormatSpec.sampleRate))
        let dataEnd = max(mixer.availableEnd ?? 0, mixer.cursor)
        let realEnd = min(targetFrames, dataEnd)

        let deadline = Date().addingTimeInterval(6)
        var produced = 0
        while mixer.cursor < realEnd, produced < 2000, Date() < deadline {
            let count = Int(min(Int64(AudioFormatSpec.framesPerChunk), realEnd - mixer.cursor))
            let start = mixer.cursor
            let samples = mixer.render(frames: count)
            guard let sampleBuffer = AudioSampleBufferFactory.make(samples: samples, startFrame: start) else { break }
            appendWaiting(sampleBuffer, input: audioInput, writer: writer)
            produced += 1
        }
        // Pad with silence so the audio track is never shorter than the movie.
        while mixer.cursor < targetFrames, produced < 4000, Date() < deadline {
            let count = Int(min(Int64(AudioFormatSpec.framesPerChunk), targetFrames - mixer.cursor))
            let start = mixer.cursor
            let samples = mixer.render(frames: count)
            guard let sampleBuffer = AudioSampleBufferFactory.make(samples: samples, startFrame: start) else { break }
            appendWaiting(sampleBuffer, input: audioInput, writer: writer)
            produced += 1
        }
        Log.info("Audio flushed: cursor=\(mixer.cursor) target=\(targetFrames) stale=\(mixer.staleFramesDropped) silence=\(mixer.silenceFramesInserted)")
    }

    private func appendWaiting(_ sampleBuffer: CMSampleBuffer, input: AVAssetWriterInput, writer: MediaWriter) {
        var waited = 0
        while !input.isReadyForMoreMediaData && waited < 2000 {
            usleep(2_000)
            waited += 2
        }
        writer.appendAudio(sampleBuffer)
    }

    // MARK: - Finish

    private func finishWriting(completion: @escaping (Result<URL, Error>) -> Void) {
        guard let writer else {
            completion(.failure(CapturePipelineError.notRunning))
            return
        }
        if writer.videoFrameCount == 0 {
            writer.cancel()
            self.writer = nil
            completion(.failure(CapturePipelineError.noFrames))
            return
        }
        recordedDuration = stopElapsed
        writer.finish { result in
            completion(result)
        }
    }

    private func abort(_ error: Error) {
        Log.error("Capture failed: \(error.localizedDescription)")
        stopAudioTimer()
        writer?.cancel()
        writer = nil
        stream = nil
        isRunning = false
    }

    // MARK: - Diagnostics

    public func audioStats() -> AudioStats {
        var stats = AudioStats()
        audioQueue.sync {
            if let mixer {
                stats.cursorFrames = mixer.cursor
                stats.availableEndFrames = mixer.availableEnd ?? 0
                stats.staleFrames = mixer.staleFramesDropped
                stats.silenceFrames = mixer.silenceFramesInserted
            }
            if let writer {
                stats.rejectedAppends = writer.audioRejectedCount
                stats.appendedSamples = writer.audioSampleCount
                stats.videoFrames = writer.videoFrameCount
                stats.droppedVideoFrames = writer.droppedVideoFrames
            }
        }
        return stats
    }

    // MARK: - Helpers

    private static func retimed(
        _ sampleBuffer: CMSampleBuffer,
        presentationTime: CMTime,
        duration: CMTime
    ) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo(
            duration: duration,
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )
        var output: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleBufferOut: &output
        )
        return status == noErr ? output : nil
    }
}

// MARK: - ScreenCaptureKit callbacks

extension CapturePipeline: SCStreamOutput, SCStreamDelegate {
    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        switch type {
        case .screen:
            handleVideo(sampleBuffer)
        case .audio:
            handleAudio(sampleBuffer, source: .system)
        case .microphone:
            handleAudio(sampleBuffer, source: .microphone)
        @unknown default:
            break
        }
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { [self] in
            guard !isStopping else { return }
            isStopping = true
            stopElapsed = timeline.elapsed(at: CMClockGetTime(clock))
            stopAudioTimer()
            Log.error("Screen capture stopped unexpectedly: \(error.localizedDescription)")
            audioQueue.sync { flushAudio(upTo: stopElapsed) }
            finishWriting { result in
                DispatchQueue.main.async { [self] in
                    onUnexpectedStop?(result, error)
                }
            }
        }
    }
}
