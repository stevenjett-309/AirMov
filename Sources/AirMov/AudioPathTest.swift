import AirMovKit
import AVFoundation
import CoreMedia

/// Exercises the audio path (mixer -> sample buffers -> writer) without
/// ScreenCaptureKit, so microphone format handling can be tested on machines
/// where screen recording permission is unavailable.
enum AudioPathTest {
    static func run(seconds: Double) -> Int32 {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("airmov-audio-\(UUID().uuidString).mp4")
        print("AirMov audio path test (\(String(format: "%.1f", seconds))s)")

        let micFormats: [(String, AVAudioFormat)] = [
            ("48k stereo float", AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!),
            ("48k mono float", AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!),
            ("44.1k mono float", AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!),
            ("16k mono float", AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!),
        ]

        for (name, micFormat) in micFormats {
            let result = attempt(url: url, seconds: seconds, micFormat: micFormat)
            print("  \(name): \(result)")
        }
        return 0
    }

    private static func attempt(url: URL, seconds: Double, micFormat: AVAudioFormat) -> String {
        guard let writer = try? MediaWriter(
            url: url, codec: .h264, width: 320, height: 240, frameRate: 30, audioEnabled: true
        ), (try? writer.start()) != nil else {
            return "writer start failed"
        }
        let mixer = AudioMixer(systemAudio: true, microphone: true)
        let anchor = CMTime.zero
        let total = Int(seconds * AudioFormatSpec.sampleRate)
        let systemFormat = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!

        var systemFrame = 0
        var micFrame = 0
        var cursor = 0
        var appended = 0
        var failure: String?

        while cursor < total {
            // Feed new source data in 20 ms slices.
            let slice = 960
            while systemFrame < cursor + 4800 {
                if let buffer = makeBuffer(format: systemFormat, frames: slice,
                                           startFrame: systemFrame, value: 0.05) {
                    mixer.append(buffer, source: .system, anchor: anchor)
                }
                systemFrame += slice
            }
            let micSlice = Int(Double(slice) * micFormat.sampleRate / 48000.0)
            while Double(micFrame) / micFormat.sampleRate < Double(cursor + 4800) / 48000.0 {
                if let buffer = makeBuffer(format: micFormat, frames: micSlice,
                                           startFrame: micFrame, value: 0.2) {
                    mixer.append(buffer, source: .microphone, anchor: anchor)
                }
                micFrame += micSlice
            }

            let end = mixer.availableEnd ?? 0
            let target = min(Int64(total), end)
            while mixer.cursor < target {
                let count = Int(min(Int64(AudioFormatSpec.framesPerChunk), target - mixer.cursor))
                let start = mixer.cursor
                let samples = mixer.render(frames: count)
                guard let sampleBuffer = AudioSampleBufferFactory.make(samples: samples, startFrame: start) else {
                    failure = "sample buffer creation failed"
                    break
                }
                if !writer.appendAudio(sampleBuffer) {
                    failure = "append failed: \(writer.firstAppendFailure ?? "unknown")"
                    break
                }
                appended += 1
            }
            if failure != nil { break }
            cursor += 4800
        }

        writer.cancel()
        try? FileManager.default.removeItem(at: url)
        if let failure { return "FAILED — \(failure)" }
        return "ok (\(appended) audio buffers, cursor=\(mixer.cursor))"
    }

    private static func makeBuffer(
        format: AVAudioFormat, frames: Int, startFrame: Int, value: Float
    ) -> CMSampleBuffer? {
        guard frames > 0,
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
        else { return nil }
        pcm.frameLength = AVAudioFrameCount(frames)
        let channels = Int(format.channelCount)
        if let data = pcm.floatChannelData {
            for channel in 0..<channels {
                for frame in 0..<frames { data[channel][frame] = value }
            }
        }

        let list = UnsafeMutableAudioBufferListPointer(pcm.mutableAudioBufferList)
        var totalBytes = 0
        for index in 0..<list.count { totalBytes += Int(list[index].mDataByteSize) }

        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: totalBytes,
            blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: totalBytes, flags: 0, blockBufferOut: &block
        ) == kCMBlockBufferNoErr, let block else { return nil }

        var offset = 0
        for index in 0..<list.count {
            let size = Int(list[index].mDataByteSize)
            if let data = list[index].mData {
                CMBlockBufferReplaceDataBytes(
                    with: data, blockBuffer: block, offsetIntoDestination: offset, dataLength: size
                )
            }
            offset += size
        }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(format.sampleRate)),
            presentationTimeStamp: CMTime(value: CMTimeValue(startFrame), timescale: CMTimeScale(format.sampleRate)),
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreate(
            allocator: kCFAllocatorDefault, dataBuffer: block, dataReady: true,
            makeDataReadyCallback: nil, refcon: nil,
            formatDescription: format.formatDescription,
            sampleCount: frames, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sampleBuffer
        )
        guard status == noErr else { return nil }
        return sampleBuffer
    }
}
