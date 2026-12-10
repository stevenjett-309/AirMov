import AVFoundation
import CoreMedia
import XCTest
@testable import AirMovKit

final class AudioFIFOTests: XCTestCase {
    func testAppendAndRead() {
        let fifo = AudioFIFO(channels: 2, capacityFrames: 8)
        let frames: [Float] = (0..<16).map { Float($0) }
        let appended = frames.withUnsafeBufferPointer { fifo.append($0.baseAddress!, frames: 8) }
        XCTAssertEqual(appended, 0)
        XCTAssertEqual(fifo.frames, 8)

        var output = [Float](repeating: 0, count: 8)
        let read = output.withUnsafeMutableBufferPointer { fifo.read(into: $0.baseAddress!, frames: 4) }
        XCTAssertEqual(read, 4)
        XCTAssertEqual(fifo.frames, 4)
        XCTAssertEqual(Array(output.prefix(8)), Array(frames.prefix(8)))
    }

    func testWrapAround() {
        let fifo = AudioFIFO(channels: 1, capacityFrames: 4)
        let first: [Float] = [1, 2, 3, 4]
        _ = first.withUnsafeBufferPointer { fifo.append($0.baseAddress!, frames: 4) }
        var sink = [Float](repeating: 0, count: 3)
        _ = sink.withUnsafeMutableBufferPointer { fifo.read(into: $0.baseAddress!, frames: 3) }
        XCTAssertEqual(Array(sink.prefix(3)), [1, 2, 3])
        let second: [Float] = [5, 6]
        _ = second.withUnsafeBufferPointer { fifo.append($0.baseAddress!, frames: 2) }
        var out = [Float](repeating: 0, count: 3)
        let count = out.withUnsafeMutableBufferPointer { fifo.read(into: $0.baseAddress!, frames: 3) }
        XCTAssertEqual(count, 3)
        XCTAssertEqual(Array(out.prefix(3)), [4, 5, 6])
    }

    func testOverflowDropsOldestFrames() {
        let fifo = AudioFIFO(channels: 1, capacityFrames: 4)
        let frames: [Float] = [1, 2, 3, 4, 5, 6]
        let dropped = frames.withUnsafeBufferPointer { fifo.append($0.baseAddress!, frames: 6) }
        XCTAssertEqual(dropped, 2)
        XCTAssertEqual(fifo.frames, 4)
        var out = [Float](repeating: 0, count: 4)
        _ = out.withUnsafeMutableBufferPointer { fifo.read(into: $0.baseAddress!, frames: 4) }
        XCTAssertEqual(out, [3, 4, 5, 6])
    }
}

final class AudioMixerTests: XCTestCase {
    private func makeSampleBuffer(
        _ samples: [Float],
        frames: Int,
        startFrame: Int64,
        format: AVAudioFormat
    ) -> CMSampleBuffer? {
        let channelCount = Int(format.channelCount)
        let byteCount = frames * channelCount * MemoryLayout<Float>.size
        var blockBuffer: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: byteCount,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: byteCount,
            flags: 0,
            blockBufferOut: &blockBuffer
        ) == kCMBlockBufferNoErr, let blockBuffer else { return nil }

        _ = samples.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(
                with: raw.baseAddress!,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: byteCount
            )
        }
        var asbd = format.streamDescription.pointee
        var formatDescription: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDescription
        ) == noErr, let formatDescription else { return nil }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(format.sampleRate)),
            presentationTimeStamp: CMTime(value: CMTimeValue(startFrame), timescale: CMTimeScale(format.sampleRate)),
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreate(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            dataReady: true,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: formatDescription,
            sampleCount: frames,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &sampleBuffer
        ) == noErr else { return nil }
        return sampleBuffer
    }

    func testMixOfTwoSources() throws {
        let mixer = AudioMixer(systemAudio: true, microphone: true)
        let anchor = CMTime(value: 0, timescale: 48_000)

        let frames = 1_000
        let system = [Float](repeating: 0.25, count: frames * 2)
        let microphone = [Float](repeating: 0.5, count: frames * 2)
        let systemBuffer = try XCTUnwrap(makeSampleBuffer(system, frames: frames, startFrame: 0, format: AudioFormatSpec.planar))
        let microphoneBuffer = try XCTUnwrap(makeSampleBuffer(microphone, frames: frames, startFrame: 0, format: AudioFormatSpec.planar))

        mixer.append(systemBuffer, source: .system, anchor: anchor)
        mixer.append(microphoneBuffer, source: .microphone, anchor: anchor)
        XCTAssertEqual(mixer.availableEnd, Int64(frames))

        let output = mixer.render(frames: frames)
        XCTAssertEqual(output.count, frames * 2)
        XCTAssertEqual(output[0], 0.75, accuracy: 0.0001)
        XCTAssertEqual(mixer.cursor, Int64(frames))
    }

    func testSilenceWhenMicrophoneIsMissing() throws {
        let mixer = AudioMixer(systemAudio: true, microphone: true)
        let frames = 480
        let system = [Float](repeating: 0.1, count: frames * 2)
        let buffer = try XCTUnwrap(makeSampleBuffer(system, frames: frames, startFrame: 0, format: AudioFormatSpec.planar))
        mixer.append(buffer, source: .system, anchor: .zero)
        let output = mixer.render(frames: frames)
        XCTAssertEqual(output[1], 0.1, accuracy: 0.0001)
    }

    func testAudioWrittenIntoMP4() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("airmov-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("audio.mp4")

        let writer = try MediaWriter(url: url, codec: .h264, width: 320, height: 240, frameRate: 30, audioEnabled: true)
        try writer.start()

        var pixelBuffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 320, 240, kCVPixelFormatType_32BGRA, nil, &pixelBuffer)
        let imageBuffer = try XCTUnwrap(pixelBuffer)
        CVPixelBufferLockBaseAddress(imageBuffer, [])
        if let base = CVPixelBufferGetBaseAddress(imageBuffer) {
            memset(base, 0x60, CVPixelBufferGetDataSize(imageBuffer))
        }
        CVPixelBufferUnlockBaseAddress(imageBuffer, [])

        let sampleRate = 48_000.0
        func tone(startingAt frameIndex: Int) -> [Float] {
            var samples = [Float](repeating: 0, count: 4_800 * 2)
            for frame in 0..<4_800 {
                let phase = Double(frameIndex + frame) / sampleRate * 440 * 2 * Double.pi
                let value = Float(sin(phase) * 0.25)
                samples[frame * 2] = value
                samples[frame * 2 + 1] = value
            }
            return samples
        }

        // Pace the appends in real time, exactly like the capture pipeline does.
        var audioChunk = 0
        for frame in 0..<30 {
            while !writer.videoInput.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            let sampleBuffer = try XCTUnwrap(PixelBufferSampleBufferFactory.make(
                pixelBuffer: imageBuffer,
                presentationTime: CMTime(value: CMTimeValue(frame), timescale: 30),
                duration: CMTime(value: 1, timescale: 30)
            ))
            XCTAssertTrue(writer.appendVideo(sampleBuffer))

            if frame % 3 == 0 && audioChunk < 10 {
                let samples = tone(startingAt: audioChunk * 4_800)
                let audioBuffer = try XCTUnwrap(AudioSampleBufferFactory.make(samples: samples, startFrame: Int64(audioChunk * 4_800)))
                XCTAssertTrue(writer.appendAudio(audioBuffer))
                audioChunk += 1
            }
            try await Task.sleep(nanoseconds: 33_000_000)
        }
        while audioChunk < 10 {
            let samples = tone(startingAt: audioChunk * 4_800)
            let audioBuffer = try XCTUnwrap(AudioSampleBufferFactory.make(samples: samples, startFrame: Int64(audioChunk * 4_800)))
            XCTAssertTrue(writer.appendAudio(audioBuffer))
            audioChunk += 1
        }
        XCTAssertEqual(writer.videoFrameCount, 30)
        XCTAssertEqual(writer.droppedVideoFrames, 0)

        let finished = expectation(description: "finish")
        var finishedURL: URL?
        writer.finish { result in
            if case .success(let finished) = result { finishedURL = finished }
            finished.fulfill()
        }
        await fulfillment(of: [finished], timeout: 20)
        let output = try XCTUnwrap(finishedURL)

        let asset = AVURLAsset(url: output)
        let tracks = try await asset.load(.tracks)
        XCTAssertEqual(tracks.filter { $0.mediaType == .video }.count, 1)
        let audioTrack = try XCTUnwrap(tracks.first { $0.mediaType == .audio })
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, 1.0, accuracy: 0.25)

        let peak = try await TestAudioReader.peakAmplitude(of: asset, track: audioTrack)
        XCTAssertGreaterThan(peak, 0.02, "The encoded audio track should contain the tone")
    }
}

enum PixelBufferSampleBufferFactory {
    static func make(pixelBuffer: CVPixelBuffer, presentationTime: CMTime, duration: CMTime) -> CMSampleBuffer? {
        var formatDescription: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        ) == noErr, let formatDescription else { return nil }
        var timing = CMSampleTimingInfo(duration: duration, presentationTimeStamp: presentationTime, decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        ) == noErr else { return nil }
        return sampleBuffer
    }
}

enum TestAudioReader {
    static func peakAmplitude(of asset: AVURLAsset, track: AVAssetTrack) async throws -> Float {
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
        guard reader.startReading() else {
            throw NSError(domain: "AirMovTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unable to start the asset reader"])
        }
        var peak: Float = 0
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
                for index in 0..<count {
                    peak = max(peak, abs(floats[index]))
                }
            }
        }
        return peak
    }
}
