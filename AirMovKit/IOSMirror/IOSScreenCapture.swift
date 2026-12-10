import AVFoundation
import CoreMedia
import CoreMediaIO
import Foundation

/// A connected iOS device that can be mirrored through QuickTime's capture path.
public struct IOSScreenDevice: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let modelID: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let maxFrameRate: Double

    public init(
        id: String,
        name: String,
        modelID: String,
        pixelWidth: Int,
        pixelHeight: Int,
        maxFrameRate: Double
    ) {
        self.id = id
        self.name = name
        self.modelID = modelID
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.maxFrameRate = maxFrameRate
    }

    public var resolutionDescription: String { "\(pixelWidth) × \(pixelHeight)" }
    public var frameRateDescription: String { "\(Int(maxFrameRate.rounded())) fps" }

    public static func == (lhs: IOSScreenDevice, rhs: IOSScreenDevice) -> Bool {
        lhs.id == rhs.id && lhs.pixelWidth == rhs.pixelWidth && lhs.pixelHeight == rhs.pixelHeight
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// iOS screen capture support.
///
/// macOS only exposes connected iPhones/iPads as capture devices after the
/// undocumented (but stable since 10.8) CoreMediaIO "allow screen capture
/// devices" property is set for the process. This is exactly what QuickTime
/// Player uses for "Movie Recording" with an iPhone.
public enum IOSScreenCapture {
    private static var didEnable = false
    private static let lock = NSLock()

    public static var isEnabled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didEnable
    }

    /// Must be called once before listing devices. The effect is asynchronous:
    /// a device that is already plugged in can take a moment (or a reconnect)
    /// to show up, which is why the UI keeps rescanning.
    public static func enable() {
        lock.lock()
        defer { lock.unlock() }
        guard !didEnable else { return }
        didEnable = true

        var allow: UInt32 = 1
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        let status = CMIOObjectSetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject),
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &allow
        )
        if status != noErr {
            Log.error("Unable to enable iOS screen capture devices (\(status))")
        }

        // Warming up the discovery subsystem is required for the "device was
        // connected" notifications to fire later on. It can take a second, so
        // keep it off the main thread.
        DispatchQueue.global(qos: .utility).async {
            _ = videoDevices()
        }
    }

    public static var discoveryTypes: [AVCaptureDevice.DeviceType] {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external]
        types.append(.continuityCamera)
        if #available(macOS 14.0, *) {
            types.append(.deskViewCamera)
        }
        return types
    }

    static func videoDevices() -> [AVCaptureDevice] {
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: discoveryTypes,
            mediaType: .video,
            position: .unspecified
        )
        return session.devices
    }

    /// All iOS devices that can be mirrored right now.
    public static func availableDevices() -> [IOSScreenDevice] {
        videoDevices()
            .filter(isIOSScreenDevice)
            .compactMap { device in
                let format = bestFormat(for: device)
                let dimensions = format.map { CMVideoFormatDescriptionGetDimensions($0.formatDescription) }
                    ?? CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
                let frameRate = format?.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 30
                return IOSScreenDevice(
                    id: device.uniqueID,
                    name: device.localizedName,
                    modelID: device.modelID,
                    pixelWidth: Int(dimensions.width),
                    pixelHeight: Int(dimensions.height),
                    maxFrameRate: frameRate
                )
            }
            .sorted { $0.name < $1.name }
    }

    public static func isIOSScreenDevice(_ device: AVCaptureDevice) -> Bool {
        if device.deviceType == .continuityCamera || device.deviceType == .deskViewCamera {
            return false
        }
        let model = device.modelID.lowercased()
        if model.contains("screencapture") || model.contains("screen-capture") || model.contains("ios-screen") {
            return true
        }
        // Fallback for systems where the model id is not descriptive: the
        // device name is the one QuickTime shows ("iPhone 屏幕" / "iPhone Screen").
        let name = device.localizedName.lowercased()
        let hasDeviceName = name.contains("iphone") || name.contains("ipad")
        let hasScreenWord = name.contains("屏幕") || name.contains("screen") || name.contains("投屏")
        return hasDeviceName && hasScreenWord
    }

    /// The highest resolution format, preferring higher frame rates.
    public static func bestFormat(for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        device.formats.max { lhs, rhs in
            let left = CMVideoFormatDescriptionGetDimensions(lhs.formatDescription)
            let right = CMVideoFormatDescriptionGetDimensions(rhs.formatDescription)
            let leftArea = Int(left.width) * Int(left.height)
            let rightArea = Int(right.width) * Int(right.height)
            if leftArea != rightArea { return leftArea < rightArea }
            let leftFPS = lhs.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
            let rightFPS = rhs.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
            return leftFPS < rightFPS
        }
    }
}
