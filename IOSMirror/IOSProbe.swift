import AirMovKit
import AppKit
import AVFoundation

/// Command line helper: lists every video capture device and highlights the
/// ones AirMov treats as iOS screen sources.
enum IOSProbe {
    static func run() -> Int32 {
        _ = NSApplication.shared
        IOSScreenCapture.enable()
        IOPlatformSleep(seconds: 3.0)

        let devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: IOSScreenCapture.discoveryTypes,
            mediaType: .video,
            position: .unspecified
        ).devices

        print("video capture devices: \(devices.count)")
        for device in devices {
            let dimensions = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
            let isIOS = IOSScreenCapture.isIOSScreenDevice(device)
            print("  \(isIOS ? "[iOS] " : "      ")name=\(device.localizedName) type=\(device.deviceType.rawValue) model=\(device.modelID) uid=\(device.uniqueID) active=\(dimensions.width)x\(dimensions.height) formats=\(device.formats.count)")
        }

        let candidates = IOSScreenCapture.availableDevices()
        print("mirrorable iOS devices: \(candidates.count)")
        for device in candidates {
            print("  \(device.name) \(device.resolutionDescription) @\(Int(device.maxFrameRate))fps")
        }
        return candidates.isEmpty ? 3 : 0
    }

    private static func IOPlatformSleep(seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }
}
