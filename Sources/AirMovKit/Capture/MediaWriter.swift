import AVFoundation
import Foundation
import VideoToolbox

public enum MediaWriterError: LocalizedError {
    case cannotCreate(String)
    case writeFailed(String)
    case noFrames

    public var errorDescription: String? {
        switch self {
        case .cannotCreate(let message), .writeFailed(let message):
            return L10n.t(.errorWriter, message)
        case .noFrames:
            return L10n.t(.errorNoFrames)
        }
    }
}

/// Wraps AVAssetWriter with the settings AirMov uses for screen content.
public final class MediaWriter {
    public let outputURL: URL
    public let videoInput: AVAssetWriterInput
    public let audioInput: AVAssetWriterInput?

    private let writer: AVAssetWriter
    private let frameRate: Int
    private var started = false
    private var finished = false

    private let statsLock = NSLock()
    private var _videoFrameCount = 0
    private var _droppedVideoFrames = 0
    private var _audioSampleCount: Int64 = 0
    private var _audioRejectedCount = 0
    private var _audioAppendFailures = 0
    private var _firstAppendFailure: String?

    public var videoFrameCount: Int { statsLock.lock(); defer { statsLock.unlock() }; return _videoFrameCount }
    public var droppedVideoFrames: Int { statsLock.lock(); defer { statsLock.unlock() }; return _droppedVideoFrames }
    public var audioSampleCount: Int64 { statsLock.lock(); defer { statsLock.unlock() }; return _audioSampleCount }
    public var audioRejectedCount: Int { statsLock.lock(); defer { statsLock.unlock() }; return _audioRejectedCount }
    public var audioAppendFailures: Int { statsLock.lock(); defer { statsLock.unlock() }; return _audioAppendFailures }
    public var firstAppendFailure: String? { statsLock.lock(); defer { statsLock.unlock() }; return _firstAppendFailure }

    private func noteAppendFailure(_ message: String, isAudio: Bool) {
        statsLock.lock()
        defer { statsLock.unlock() }
        if isAudio { _audioAppendFailures += 1 }
        if _firstAppendFailure == nil { _firstAppendFailure = message }
    }

    public init(
        url: URL,
        codec: AVVideoCodecType,
        width: Int,
        height: Int,
        frameRate: Int,
        audioEnabled: Bool
    ) throws {
        self.outputURL = url
        self.frameRate = max(1, frameRate)

        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }

        do {
            writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        } catch {
            throw MediaWriterError.cannotCreate(error.localizedDescription)
        }
        // Note: enabling fast-start (moov atom relocation) makes AVAssetWriter
        // fail with OSStatus -16122 when an AAC track is present. Local files do
        // not need it, so it stays off for reliability.
        writer.shouldOptimizeForNetworkUse = false

        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: Self.bitRate(width: width, height: height, frameRate: frameRate, codec: codec),
            AVVideoExpectedSourceFrameRateKey: frameRate,
            AVVideoMaxKeyFrameIntervalKey: max(1, frameRate * 2),
            AVVideoAllowFrameReorderingKey: true,
        ]
        switch codec {
        case .hevc:
            compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main_AutoLevel as String
        default:
            compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]

        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(videoInput) else {
            throw MediaWriterError.cannotCreate("The video input is not compatible with MP4.")
        }
        writer.add(videoInput)

        if audioEnabled {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: AudioFormatSpec.sampleRate,
                AVNumberOfChannelsKey: AudioFormatSpec.channelCount,
                AVEncoderBitRateKey: 192_000,
            ]
            let input = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: audioSettings,
                sourceFormatHint: AudioFormatSpec.pcmFormatDescription
            )
            input.expectsMediaDataInRealTime = true
            if writer.canAdd(input) {
                writer.add(input)
                audioInput = input
            } else {
                Log.error("The AAC audio input could not be added; recording without audio.")
                audioInput = nil
            }
        } else {
            audioInput = nil
        }
    }

    public func start() throws {
        guard !started else { return }
        guard writer.startWriting() else {
            throw MediaWriterError.writeFailed(writer.error?.localizedDescription ?? "AVAssetWriter refused to start")
        }
        writer.startSession(atSourceTime: .zero)
        started = true
    }

    @discardableResult
    public func appendVideo(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard started, !finished else { return false }
        guard CMSampleBufferGetNumSamples(sampleBuffer) > 0,
              CMSampleBufferGetImageBuffer(sampleBuffer) != nil
        else {
            statsLock.lock()
            _droppedVideoFrames += 1
            statsLock.unlock()
            return false
        }
        guard videoInput.isReadyForMoreMediaData else {
            statsLock.lock()
            _droppedVideoFrames += 1
            statsLock.unlock()
            return false
        }
        guard videoInput.append(sampleBuffer) else {
            Log.error("Video buffer rejected: samples=\(CMSampleBufferGetNumSamples(sampleBuffer)) image=\(CMSampleBufferGetImageBuffer(sampleBuffer) != nil) ready=\(sampleBuffer.dataReadiness == .ready)")
            let message = "video: \(writer.error?.localizedDescription ?? "unknown")"
            noteAppendFailure(message, isAudio: false)
            Log.error("Video append failed: \(message)")
            return false
        }
        statsLock.lock()
        _videoFrameCount += 1
        statsLock.unlock()
        return true
    }

    @discardableResult
    public func appendAudio(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard started, !finished, let audioInput else { return false }
        guard CMSampleBufferGetNumSamples(sampleBuffer) > 0,
              let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer),
              CMBlockBufferGetDataLength(dataBuffer) > 0
        else {
            statsLock.lock()
            _audioRejectedCount += 1
            statsLock.unlock()
            return false
        }
        guard audioInput.isReadyForMoreMediaData else {
            statsLock.lock()
            _audioRejectedCount += 1
            statsLock.unlock()
            return false
        }
        guard audioInput.append(sampleBuffer) else {
            let bytes = CMSampleBufferGetDataBuffer(sampleBuffer).map { CMBlockBufferGetDataLength($0) } ?? 0
            Log.error("Audio buffer rejected: samples=\(CMSampleBufferGetNumSamples(sampleBuffer)) bytes=\(bytes) ready=\(sampleBuffer.dataReadiness == .ready)")
            let message = "audio: \(writer.error?.localizedDescription ?? "unknown")"
            if let error = writer.error as NSError? {
                Log.error("Audio append failed. userInfo: \(error.userInfo)")
            }
            noteAppendFailure(message, isAudio: true)
            Log.error("Audio append failed: \(message)")
            return false
        }
        statsLock.lock()
        _audioSampleCount += Int64(CMSampleBufferGetNumSamples(sampleBuffer))
        statsLock.unlock()
        return true
    }

    public func finish(completion: @escaping (Result<URL, Error>) -> Void) {
        guard started, !finished else {
            completion(.failure(MediaWriterError.writeFailed("The writer is not running.")))
            return
        }
        finished = true
        videoInput.markAsFinished()
        audioInput?.markAsFinished()
        let url = outputURL
        writer.finishWriting { [writer, self] in
            if writer.status == .completed {
                completion(.success(url))
            } else {
                completion(.failure(MediaWriterError.writeFailed(Self.describe(writer, self))))
            }
        }
    }

    public func cancel() {
        guard !finished else { return }
        finished = true
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: outputURL)
    }

    private static func describe(_ writer: AVAssetWriter, _ mediaWriter: MediaWriter) -> String {
        var parts: [String] = ["status=\(writer.status.rawValue)"]
        if let error = writer.error as NSError? {
            parts.append("\(error.domain)/\(error.code): \(error.localizedDescription)")
            if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
                parts.append("underlying=\(underlying.domain)/\(underlying.code): \(underlying.localizedDescription)")
            }
        }
        parts.append("video=\(mediaWriter.videoFrameCount)")
        parts.append("audio=\(mediaWriter.audioSampleCount)")
        if let failure = mediaWriter.firstAppendFailure {
            parts.append("firstFailure=\(failure)")
        }
        return parts.joined(separator: " | ")
    }

    private static func bitRate(width: Int, height: Int, frameRate: Int, codec: AVVideoCodecType) -> Int {
        let bitsPerPixel = codec == .hevc ? 0.045 : 0.07
        let raw = Double(width * height) * Double(max(1, frameRate)) * bitsPerPixel
        return Int(min(max(raw, 3_000_000), 80_000_000))
    }
}
