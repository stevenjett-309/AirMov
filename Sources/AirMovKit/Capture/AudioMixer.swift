import AVFoundation
import CoreMedia
import CoreAudio

/// Mixes the system audio stream together with the microphone stream on a
/// shared 48 kHz timeline.
///
/// The mixer is driven by the capture queue only. Samples are positioned by
/// their presentation timestamps relative to the first video frame, so slow or
/// late buffers never shift the mix relative to the picture.
public final class AudioMixer {
    public enum Source: Int, CaseIterable, Sendable {
        case system = 0
        case microphone = 1
    }

    fileprivate final class Track {
        let fifo = AudioFIFO(
            channels: AudioFormatSpec.channelCount,
            capacityFrames: Int(AudioFormatSpec.sampleRate) * 5
        )
        var converter: AVAudioConverter?
        var converterInputFormat: AVAudioFormat?
        var nextIndex: Int64?
        var hasReceivedData = false
        var isEnabled = false
        var scratch: [Float] = []
        var staleFramesDropped: Int64 = 0
        var silenceFramesInserted: Int64 = 0
        var lastAppendHostTime: TimeInterval = 0
    }

    private let tracks: [Track] = [Track(), Track()]

    /// Number of frames that have been emitted so far.
    public private(set) var cursor: Int64 = 0
    /// Diagnostics: frames that arrived too late to be used, and silence the
    /// mixer had to synthesise because a source fell behind.
    public var staleFramesDropped: Int64 { tracks.reduce(0) { $0 + $1.staleFramesDropped } }
    public var silenceFramesInserted: Int64 { tracks.reduce(0) { $0 + $1.silenceFramesInserted } }

    public init(systemAudio: Bool, microphone: Bool) {
        tracks[Source.system.rawValue].isEnabled = systemAudio
        tracks[Source.microphone.rawValue].isEnabled = microphone
    }

    public var hasAnyData: Bool {
        tracks.contains { $0.isEnabled && $0.hasReceivedData }
    }

    /// Lowest end-of-data position across the enabled tracks, or nil when no
    /// enabled track produced anything yet.
    public var availableEnd: Int64? {
        let now = CACurrentMediaTime()
        var end: Int64?
        for track in tracks where track.isEnabled && track.hasReceivedData {
            // A source that stopped delivering (unplugged microphone, capture
            // hiccup) must not stall the other one; its silence is filled in by
            // the timeline instead.
            if now - track.lastAppendHostTime > 2.0 { continue }
            guard let trackEnd = track.nextIndex else { continue }
            end = min(end ?? trackEnd, trackEnd)
        }
        return end
    }

    /// - Parameter anchor: the first video frame's presentation time.
    public func append(_ sampleBuffer: CMSampleBuffer, source: Source, anchor: CMTime) {
        let track = tracks[source.rawValue]
        guard track.isEnabled, anchor.isValid else { return }
        let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard presentationTime.isValid else { return }
        guard let samples = convert(sampleBuffer, track: track) else { return }
        let frameCount = samples.count / AudioFormatSpec.channelCount
        guard frameCount > 0 else { return }
        let relative = CMTimeSubtract(presentationTime, anchor)
        let startFrame = Int64((CMTimeGetSeconds(relative) * AudioFormatSpec.sampleRate).rounded())
        samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            track.append(base, frames: frameCount, startFrame: startFrame)
        }
    }

    /// Produces the next frames of the mix, advancing the cursor.
    public func render(frames: Int) -> [Float] {
        precondition(frames > 0)
        var output = [Float](repeating: 0, count: frames * AudioFormatSpec.channelCount)
        output.withUnsafeMutableBufferPointer { destination in
            guard let base = destination.baseAddress else { return }
            for track in tracks where track.isEnabled {
                track.mix(into: base, frames: frames, at: cursor)
            }
            let count = frames * AudioFormatSpec.channelCount
            for index in 0..<count {
                let value = base[index]
                // A malformed source buffer (NaN/Inf from a misbehaving
                // microphone driver) must never reach the AAC encoder.
                base[index] = value.isFinite ? max(-1, min(1, value)) : 0
            }
        }
        cursor += Int64(frames)
        return output
    }

    public func reset() {
        cursor = 0
        for track in tracks {
            track.fifo.removeAll()
            track.nextIndex = nil
            track.hasReceivedData = false
            track.converter = nil
            track.converterInputFormat = nil
        }
    }

    // MARK: - Conversion

    private func convert(_ sampleBuffer: CMSampleBuffer, track: Track) -> [Float]? {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPointer = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)
        else { return nil }
        let asbd = asbdPointer.pointee
        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0 else { return nil }

        let isNativeFloatStereo = asbd.mFormatID == kAudioFormatLinearPCM
            && (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
            && asbd.mBitsPerChannel == 32
            && asbd.mSampleRate == AudioFormatSpec.sampleRate
            && asbd.mChannelsPerFrame == UInt32(AudioFormatSpec.channelCount)

        if isNativeFloatStereo {
            return extractFloatStereo(sampleBuffer, frameCount: frameCount)
        }
        return convertWithAVAudioConverter(sampleBuffer, asbd: asbd, frameCount: frameCount, track: track)
    }

    /// Runs a closure with the sample buffer's AudioBufferList. The list (and
    /// its backing block buffer) stays alive for the duration of the closure.
    private func withAudioBufferList<T>(
        _ sampleBuffer: CMSampleBuffer,
        _ body: (UnsafeMutablePointer<AudioBufferList>) -> T?
    ) -> T? {
        var sizeNeeded = 0
        let sizeStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &sizeNeeded,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: nil
        )
        guard sizeStatus == noErr, sizeNeeded > 0 else { return nil }

        let raw = UnsafeMutableRawPointer.allocate(byteCount: sizeNeeded, alignment: 16)
        defer { raw.deallocate() }
        let list = raw.bindMemory(to: AudioBufferList.self, capacity: 1)

        var retainedBlock: CMBlockBuffer?
        let fillStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: list,
            bufferListSize: sizeNeeded,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &retainedBlock
        )
        guard fillStatus == noErr else { return nil }
        let result = body(list)
        _ = retainedBlock // keep the block buffer alive until here
        return result
    }

    private func extractFloatStereo(_ sampleBuffer: CMSampleBuffer, frameCount: Int) -> [Float]? {
        withAudioBufferList(sampleBuffer) { list in
            let buffers = Int(UnsafeMutableAudioBufferListPointer(list).count)
            var output = [Float](repeating: 0, count: frameCount * AudioFormatSpec.channelCount)
            output.withUnsafeMutableBufferPointer { destination in
                guard let base = destination.baseAddress else { return }
                let pointer = UnsafeMutableAudioBufferListPointer(list)
                if buffers == 1, let data = pointer[0].mData {
                    base.update(from: data.assumingMemoryBound(to: Float.self), count: frameCount * 2)
                } else if buffers >= 2,
                          let leftData = pointer[0].mData,
                          let rightData = pointer[1].mData {
                    let left = leftData.assumingMemoryBound(to: Float.self)
                    let right = rightData.assumingMemoryBound(to: Float.self)
                    for frame in 0..<frameCount {
                        base[frame * 2] = left[frame]
                        base[frame * 2 + 1] = right[frame]
                    }
                }
            }
            return output
        }
    }

    private func convertWithAVAudioConverter(
        _ sampleBuffer: CMSampleBuffer,
        asbd: AudioStreamBasicDescription,
        frameCount: Int,
        track: Track
    ) -> [Float]? {
        var description = asbd
        guard let sourceFormat = AVAudioFormat(streamDescription: &description) else { return nil }

        return withAudioBufferList(sampleBuffer) { list in
            guard let input = AVAudioPCMBuffer(
                pcmFormat: sourceFormat,
                bufferListNoCopy: UnsafePointer(list),
                deallocator: nil
            ) else { return nil }
            input.frameLength = AVAudioFrameCount(frameCount)

            let converter: AVAudioConverter
            if let existing = track.converter, track.converterInputFormat == sourceFormat {
                converter = existing
            } else {
                guard let created = AVAudioConverter(from: sourceFormat, to: AudioFormatSpec.planar) else {
                    Log.error("Unable to create an audio converter from \(sourceFormat)")
                    return nil
                }
                if sourceFormat.channelCount == 1 {
                    created.channelMap = [0, 0]
                }
                created.sampleRateConverterQuality = AVAudioQuality.max.rawValue
                track.converter = created
                track.converterInputFormat = sourceFormat
                converter = created
            }

            let ratio = AudioFormatSpec.sampleRate / sourceFormat.sampleRate
            let capacity = AVAudioFrameCount((Double(frameCount) * ratio).rounded(.up)) + 1024
            guard let output = AVAudioPCMBuffer(pcmFormat: AudioFormatSpec.planar, frameCapacity: capacity) else {
                return nil
            }

            var supplied = false
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) { _, outStatus in
                if supplied {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                supplied = true
                outStatus.pointee = .haveData
                return input
            }
            if status == .error {
                Log.error("Audio conversion failed: \(conversionError?.localizedDescription ?? "unknown")")
                return nil
            }
            let frames = Int(output.frameLength)
            guard frames > 0, let channels = output.floatChannelData else { return nil }
            var result = [Float](repeating: 0, count: frames * AudioFormatSpec.channelCount)
            for frame in 0..<frames {
                result[frame * 2] = channels[0][frame]
                result[frame * 2 + 1] = channels[1][frame]
            }
            return result
        }
    }
}

private extension AudioMixer.Track {
    func append(_ samples: UnsafePointer<Float>, frames: Int, startFrame: Int64) {
        var base = samples
        var count = frames
        if nextIndex == nil { nextIndex = startFrame }
        guard let next = nextIndex else { return }

        let tolerance: Int64 = 4_800 // 100 ms of jitter is absorbed, not padded
        if startFrame > next + tolerance {
            let gap = Int(min(startFrame - next, Int64(Int(AudioFormatSpec.sampleRate) * 5)))
            if gap > 0 {
                fifo.appendSilence(frames: gap)
                nextIndex = next + Int64(gap)
                silenceFramesInserted += Int64(gap)
            }
        } else if startFrame < next {
            let overlap = Int(min(next - startFrame, Int64(count)))
            if overlap >= count {
                staleFramesDropped += Int64(count)
                return
            }
            staleFramesDropped += Int64(overlap)
            base = base.advanced(by: overlap * AudioFormatSpec.channelCount)
            count -= overlap
        }
        guard count > 0 else { return }
        _ = fifo.append(base, frames: count)
        nextIndex? += Int64(count)
        hasReceivedData = true
        lastAppendHostTime = CACurrentMediaTime()
    }

    func mix(into destination: UnsafeMutablePointer<Float>, frames: Int, at outputStart: Int64) {
        guard isEnabled, hasReceivedData, let end = nextIndex else { return }
        let startIndex = end - Int64(fifo.frames)
        if outputStart > startIndex {
            let skip = min(Int(outputStart - startIndex), fifo.frames)
            fifo.drop(frames: skip)
        }
        guard fifo.frames > 0 else { return }
        let currentStart = (nextIndex ?? end) - Int64(fifo.frames)
        guard currentStart <= outputStart else { return }
        let lead = Int(outputStart - currentStart)
        if lead > 0 { fifo.drop(frames: lead) }

        let available = min(frames, fifo.frames)
        guard available > 0 else { return }
        let needed = available * AudioFormatSpec.channelCount
        if scratch.count < needed { scratch = [Float](repeating: 0, count: needed) }
        let read = scratch.withUnsafeMutableBufferPointer { buffer -> Int in
            guard let base = buffer.baseAddress else { return 0 }
            return fifo.read(into: base, frames: available)
        }
        guard read > 0 else { return }
        for index in 0..<(read * AudioFormatSpec.channelCount) {
            destination[index] += scratch[index]
        }
    }
}
