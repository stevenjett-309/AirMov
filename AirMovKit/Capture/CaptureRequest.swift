import CoreGraphics
import Foundation

/// A serialisable description of what should be recorded.
public struct CaptureRequest: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The whole display.
        case display(displayID: CGDirectDisplayID)
        /// A portion of a display. The rectangle is in display points with a
        /// top-left origin, matching ScreenCaptureKit's coordinate space.
        case area(displayID: CGDirectDisplayID, rect: CGRect)
        /// A single window (including its own audio).
        case window(windowID: CGWindowID)
    }

    public var kind: Kind

    public init(kind: Kind) {
        self.kind = kind
    }

    public var displayID: CGDirectDisplayID? {
        switch kind {
        case .display(let id), .area(let id, _): return id
        case .window: return nil
        }
    }

    public var areaRect: CGRect? {
        if case .area(_, let rect) = kind { return rect }
        return nil
    }

    public var isWindow: Bool {
        if case .window = kind { return true }
        return false
    }
}

/// Everything the recorder needs to start, snapshot from AppSettings.
public struct RecordingOptions: Sendable {
    public var systemAudio: Bool = true
    public var microphone: Bool = false
    public var microphoneDeviceID: String?
    public var frameRate: Int = 60
    public var resolution: ResolutionChoice = .native
    public var codec: VideoCodecChoice = .hevc
    public var showsCursor: Bool = true
    public var showMouseClicks: Bool = false
    public var countdown: Int = 3
    public var saveDirectory: URL

    public init(saveDirectory: URL) {
        self.saveDirectory = saveDirectory
    }

    public var hasAudio: Bool { systemAudio || microphone }
}
