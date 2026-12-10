import Foundation

/// A fixed capacity ring buffer of interleaved Float32 frames.
/// Not thread safe: the mixer only touches it from the capture queue.
final class AudioFIFO {
    private var storage: [Float]
    private var readIndex = 0
    private var writeIndex = 0
    private(set) var frames = 0
    let channels: Int

    var capacityFrames: Int { storage.count / channels }

    init(channels: Int, capacityFrames: Int) {
        precondition(channels > 0 && capacityFrames > 0)
        self.channels = channels
        self.storage = [Float](repeating: 0, count: capacityFrames * channels)
    }

    /// Appends frames, dropping the oldest frames when the buffer is full.
    /// Returns the number of frames that were dropped from the front.
    @discardableResult
    func append(_ source: UnsafePointer<Float>, frames newFrames: Int) -> Int {
        guard newFrames > 0 else { return 0 }
        let capacity = capacityFrames
        var source = source
        var count = newFrames
        var dropped = 0
        if count > capacity {
            let skip = count - capacity
            source = source.advanced(by: skip * channels)
            count = capacity
            dropped = skip
        }
        // Make room by discarding the oldest frames.
        let overflow = frames + count - capacity
        if overflow > 0 {
            drop(frames: overflow)
            dropped += overflow
        }

        let floats = count * channels
        let total = storage.count
        storage.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var remaining = floats
            var offset = 0
            var writePosition = writeIndex
            while remaining > 0 {
                let space = total - writePosition
                let chunk = min(space, remaining)
                (base + writePosition).update(from: source + offset, count: chunk)
                writePosition = (writePosition + chunk) % total
                offset += chunk
                remaining -= chunk
            }
            writeIndex = writePosition
        }
        frames += count
        return dropped
    }

    @discardableResult
    func appendSilence(frames newFrames: Int) -> Int {
        guard newFrames > 0 else { return 0 }
        var zeros = [Float](repeating: 0, count: min(newFrames, capacityFrames) * channels)
        return zeros.withUnsafeBufferPointer { buffer in
            append(buffer.baseAddress!, frames: min(newFrames, capacityFrames))
        }
    }

    @discardableResult
    func read(into destination: UnsafeMutablePointer<Float>, frames requested: Int) -> Int {
        let count = min(requested, frames)
        guard count > 0 else { return 0 }
        let floats = count * channels
        let total = storage.count
        storage.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var remaining = floats
            var offset = 0
            var readPosition = readIndex
            while remaining > 0 {
                let available = total - readPosition
                let chunk = min(available, remaining)
                (destination + offset).update(from: base + readPosition, count: chunk)
                readPosition = (readPosition + chunk) % total
                offset += chunk
                remaining -= chunk
            }
            readIndex = readPosition
        }
        frames -= count
        return count
    }

    func drop(frames count: Int) {
        let n = min(count, frames)
        guard n > 0 else { return }
        readIndex = (readIndex + n * channels) % storage.count
        frames -= n
    }

    func removeAll() {
        readIndex = 0
        writeIndex = 0
        frames = 0
    }
}
