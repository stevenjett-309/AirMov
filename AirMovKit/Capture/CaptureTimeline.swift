import CoreMedia
import Foundation

/// The shared A/V timeline.
///
/// The video path (capture queue) anchors the timeline with the first frame's
/// presentation time; the audio path (audio queue) reads it to place samples.
/// Pause state lives here as well so both paths agree on what "now" means.
public final class CaptureTimeline {
    private let lock = NSLock()
    private var anchorTime: CMTime = .invalid
    private var pausedTotal: TimeInterval = 0
    private var pauseStartedAt: CMTime = .invalid
    private var paused = false

    public init() {}

    /// Sets the anchor on the first call and reports whether it was new.
    @discardableResult
    public func setAnchorIfNeeded(_ time: CMTime) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !anchorTime.isValid else { return false }
        anchorTime = time
        return true
    }

    public var anchor: CMTime {
        lock.lock()
        defer { lock.unlock() }
        return anchorTime
    }

    public var isPaused: Bool {
        lock.lock()
        defer { lock.unlock() }
        return paused
    }

    public var pausedDuration: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return pausedTotal
    }

    public func pause(at now: CMTime) {
        lock.lock()
        defer { lock.unlock() }
        guard !paused else { return }
        paused = true
        pauseStartedAt = now
    }

    public func resume(at now: CMTime) {
        lock.lock()
        defer { lock.unlock() }
        guard paused else { return }
        if pauseStartedAt.isValid {
            pausedTotal += max(0, CMTimeGetSeconds(CMTimeSubtract(now, pauseStartedAt)))
        }
        pauseStartedAt = .invalid
        paused = false
    }

    /// Recording time (video timeline) at a given clock instant.
    public func elapsed(at now: CMTime) -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        guard anchorTime.isValid else { return 0 }
        if paused, pauseStartedAt.isValid {
            return max(0, CMTimeGetSeconds(CMTimeSubtract(pauseStartedAt, anchorTime)) - pausedTotal)
        }
        return max(0, CMTimeGetSeconds(CMTimeSubtract(now, anchorTime)) - pausedTotal)
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        anchorTime = .invalid
        pausedTotal = 0
        pauseStartedAt = .invalid
        paused = false
    }
}
