import AVFoundation
import CoreMedia

/// Format conventions for the audio pipeline:
///
/// * ScreenCaptureKit delivers the system mix at 48 kHz stereo Float32.
/// * The microphone arrives in the device's native format.
/// * Everything is converted to interleaved Float32 / 48 kHz / stereo before it
///   is handed to the AAC encoder.
public enum AudioFormatSpec {
    public static let sampleRate: Double = 48_000
    public static let channelCount: Int = 2
    /// 100 ms of audio per append, matching typical ScreenCaptureKit cadence.
    public static let framesPerChunk = 4_800

    /// Planar float format used by AVAudioConverter.
    public static let planar: AVAudioFormat = {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: AVAudioChannelCount(channelCount),
            interleaved: false
        ) else {
            fatalError("Unable to build the canonical audio format")
        }
        return format
    }()

    /// Interleaved format written into the movie file.
    public static let pcmFormatDescription: CMAudioFormatDescription = {
        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(channelCount * MemoryLayout<Float>.size),
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(channelCount * MemoryLayout<Float>.size),
            mChannelsPerFrame: UInt32(channelCount),
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = kAudioChannelLayoutTag_Stereo
        var formatDescription: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &description,
            layoutSize: MemoryLayout<AudioChannelLayout>.size,
            layout: &layout,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDescription
        )
        guard status == noErr, let formatDescription else {
            fatalError("Unable to build the PCM format description (\(status))")
        }
        return formatDescription
    }()
}
