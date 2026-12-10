import AirMovKit
import AppKit

enum Diagnostics {
    static func run() {
        print(text())
    }

    static func text() -> String {
        var lines: [String] = []
        lines.append("AirMov diagnostics")
        lines.append("  bundle:          \(Bundle.main.bundlePath)")
        lines.append("  bundle id:       \(Bundle.main.bundleIdentifier ?? "—")")
        lines.append("  version:         \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")")
        lines.append("  macOS:           \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("  screen capture:  \(Permissions.screenRecording == .granted ? "granted" : "not granted")")
        lines.append("  microphone:      \(Permissions.microphone.isGranted ? "granted" : "not granted")")
        let devices = MicrophoneDevice.availableDevices()
        lines.append("  microphones:     \(devices.isEmpty ? "—" : devices.map(\.name).joined(separator: ", "))")
        lines.append("  displays:        \(NSScreen.screens.count)")
        for screen in NSScreen.screens {
            lines.append("    - \(Int(screen.frame.width))x\(Int(screen.frame.height)) @\(screen.backingScaleFactor)x display=\(screen.displayID.map(String.init) ?? "?")")
        }
        return lines.joined(separator: "\n")
    }
}
