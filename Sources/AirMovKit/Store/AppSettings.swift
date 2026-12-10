import AppKit
import AVFoundation
import Foundation

public enum VideoCodecChoice: String, CaseIterable, Sendable {
    case hevc
    case h264

    public var displayName: String {
        switch self {
        case .hevc: return L10n.t(.codecHEVC)
        case .h264: return L10n.t(.codecH264)
        }
    }

    public var codecType: AVVideoCodecType {
        switch self {
        case .hevc: return .hevc
        case .h264: return .h264
        }
    }
}

public enum ResolutionChoice: String, CaseIterable, Sendable {
    case native
    case p1080
    case p720

    public var displayName: String {
        switch self {
        case .native: return L10n.t(.resolutionNative)
        case .p1080: return L10n.t(.resolution1080)
        case .p720: return L10n.t(.resolution720)
        }
    }

    /// Maximum output height in pixels; nil keeps the native resolution.
    public var maxHeight: Int? {
        switch self {
        case .native: return nil
        case .p1080: return 1080
        case .p720: return 720
        }
    }
}

public struct MicrophoneDevice: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String

    public static func availableDevices() -> [MicrophoneDevice] {
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )
        return session.devices.map { MicrophoneDevice(id: $0.uniqueID, name: $0.localizedName) }
    }

    public static var systemDefault: MicrophoneDevice? {
        guard let device = AVCaptureDevice.default(for: .audio) else { return nil }
        return MicrophoneDevice(id: device.uniqueID, name: device.localizedName)
    }
}

/// User-facing preferences, persisted in UserDefaults.
@MainActor
public final class AppSettings: ObservableObject {
    public static let shared = AppSettings()

    private enum Key {
        static let systemAudio = "capture.systemAudio"
        static let microphone = "capture.microphone"
        static let microphoneDevice = "capture.microphoneDevice"
        static let showsCursor = "capture.showsCursor"
        static let showMouseClicks = "capture.showMouseClicks"
        static let frameRate = "capture.frameRate"
        static let resolution = "capture.resolution"
        static let codec = "capture.codec"
        static let saveDirectory = "output.directory"
        static let countdown = "capture.countdown"
        static let showThumbnail = "output.showThumbnail"
        static let revealAfterStop = "output.revealAfterStop"
        static let launchAtLogin = "app.launchAtLogin"
        static let hotkeyEnabled = "hotkey.enabled"
        static let hotkeyKeyCode = "hotkey.keyCode"
        static let hotkeyModifiers = "hotkey.modifiers"
        static let language = "app.language"
        static let mirrorAlwaysOnTop = "mirror.alwaysOnTop"
    }

    private let defaults = UserDefaults.standard

    @Published public var captureSystemAudio: Bool {
        didSet { defaults.set(captureSystemAudio, forKey: Key.systemAudio) }
    }
    @Published public var captureMicrophone: Bool {
        didSet { defaults.set(captureMicrophone, forKey: Key.microphone) }
    }
    /// nil means "system default input".
    @Published public var microphoneDeviceID: String? {
        didSet { defaults.set(microphoneDeviceID, forKey: Key.microphoneDevice) }
    }
    @Published public var showsCursor: Bool {
        didSet { defaults.set(showsCursor, forKey: Key.showsCursor) }
    }
    @Published public var showMouseClicks: Bool {
        didSet { defaults.set(showMouseClicks, forKey: Key.showMouseClicks) }
    }
    @Published public var frameRate: Int {
        didSet { defaults.set(frameRate, forKey: Key.frameRate) }
    }
    @Published public var resolution: ResolutionChoice {
        didSet { defaults.set(resolution.rawValue, forKey: Key.resolution) }
    }
    @Published public var codec: VideoCodecChoice {
        didSet { defaults.set(codec.rawValue, forKey: Key.codec) }
    }
    @Published public var saveDirectory: URL {
        didSet { defaults.set(saveDirectory.path, forKey: Key.saveDirectory) }
    }
    @Published public var countdown: Int {
        didSet { defaults.set(countdown, forKey: Key.countdown) }
    }
    @Published public var showThumbnail: Bool {
        didSet { defaults.set(showThumbnail, forKey: Key.showThumbnail) }
    }
    @Published public var revealAfterStop: Bool {
        didSet { defaults.set(revealAfterStop, forKey: Key.revealAfterStop) }
    }
    @Published public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Key.launchAtLogin) }
    }
    @Published public var hotkeyEnabled: Bool {
        didSet { defaults.set(hotkeyEnabled, forKey: Key.hotkeyEnabled) }
    }
    @Published public var hotkeyKeyCode: UInt32 {
        didSet { defaults.set(Int(hotkeyKeyCode), forKey: Key.hotkeyKeyCode) }
    }
    @Published public var hotkeyModifiers: UInt32 {
        didSet { defaults.set(Int(hotkeyModifiers), forKey: Key.hotkeyModifiers) }
    }
    @Published public var mirrorAlwaysOnTop: Bool {
        didSet { defaults.set(mirrorAlwaysOnTop, forKey: Key.mirrorAlwaysOnTop) }
    }
    @Published public var language: L10n.Language? {
        didSet {
            defaults.set(language?.rawValue, forKey: Key.language)
            L10n.current = language ?? .detect()
        }
    }

    // Not persisted: refreshed from the system.
    @Published public var microphoneDevices: [MicrophoneDevice] = []

    public init() {
        defaults.register(defaults: [
            Key.systemAudio: true,
            Key.microphone: false,
            Key.showsCursor: true,
            Key.showMouseClicks: false,
            Key.frameRate: 60,
            Key.resolution: ResolutionChoice.native.rawValue,
            Key.codec: VideoCodecChoice.hevc.rawValue,
            Key.countdown: 3,
            Key.showThumbnail: true,
            Key.revealAfterStop: false,
            Key.hotkeyEnabled: true,
            Key.hotkeyKeyCode: 15, // kVK_ANSI_R
            Key.hotkeyModifiers: HotKeyModifiers.default,
            Key.mirrorAlwaysOnTop: false,
        ])

        captureSystemAudio = defaults.bool(forKey: Key.systemAudio)
        captureMicrophone = defaults.bool(forKey: Key.microphone)
        microphoneDeviceID = defaults.string(forKey: Key.microphoneDevice)
        showsCursor = defaults.bool(forKey: Key.showsCursor)
        showMouseClicks = defaults.bool(forKey: Key.showMouseClicks)
        frameRate = defaults.integer(forKey: Key.frameRate)
        resolution = ResolutionChoice(rawValue: defaults.string(forKey: Key.resolution) ?? "") ?? .native
        codec = VideoCodecChoice(rawValue: defaults.string(forKey: Key.codec) ?? "") ?? .hevc
        countdown = defaults.integer(forKey: Key.countdown)
        showThumbnail = defaults.bool(forKey: Key.showThumbnail)
        revealAfterStop = defaults.bool(forKey: Key.revealAfterStop)
        launchAtLogin = defaults.bool(forKey: Key.launchAtLogin)
        hotkeyEnabled = defaults.bool(forKey: Key.hotkeyEnabled)
        hotkeyKeyCode = UInt32(defaults.integer(forKey: Key.hotkeyKeyCode))
        hotkeyModifiers = UInt32(defaults.integer(forKey: Key.hotkeyModifiers))
        mirrorAlwaysOnTop = defaults.bool(forKey: Key.mirrorAlwaysOnTop)
        let storedLanguage = (defaults.string(forKey: Key.language)).flatMap(L10n.Language.init(rawValue:))
        language = storedLanguage
        L10n.current = storedLanguage ?? .detect()

        if let saved = defaults.string(forKey: Key.saveDirectory) {
            saveDirectory = URL(fileURLWithPath: saved, isDirectory: true)
        } else {
            saveDirectory = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        }

        if frameRate != 30 && frameRate != 60 { frameRate = 60 }
        microphoneDevices = MicrophoneDevice.availableDevices()
    }

    public func refreshMicrophoneDevices() {
        microphoneDevices = MicrophoneDevice.availableDevices()
    }

    public var resolvedMicrophoneDeviceID: String? {
        guard let id = microphoneDeviceID else { return nil }
        // Fall back to the system default when the saved device disappeared.
        if microphoneDevices.contains(where: { $0.id == id }) { return id }
        return nil
    }

    public var effectiveMicName: String {
        if let id = resolvedMicrophoneDeviceID,
           let device = microphoneDevices.first(where: { $0.id == id }) {
            return device.name
        }
        return L10n.t(.microphoneSystemDefault)
    }

    /// Friends name for the configured folder (影片 / 桌面 instead of the raw name).
    public var saveDirectoryDisplayName: String {
        let standardized = saveDirectory.standardizedFileURL.path
        if let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first?.standardizedFileURL.path,
           movies == standardized {
            return L10n.t(.folderMovies)
        }
        if let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.standardizedFileURL.path,
           desktop == standardized {
            return L10n.t(.folderDesktop)
        }
        let name = saveDirectory.lastPathComponent
        return name.isEmpty ? saveDirectory.path : name
    }

    public func ensureSaveDirectoryExists() throws {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: saveDirectory.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return
        }
        try FileManager.default.createDirectory(at: saveDirectory, withIntermediateDirectories: true)
    }
}
