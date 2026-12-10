import AVFoundation
import AppKit
import CoreGraphics
import Foundation

/// Centralised TCC checks so the UI and the recorder agree on the state.
public enum Permissions {
    public enum Status: String, Sendable {
        case granted
        case denied
        case notDetermined

        public var isGranted: Bool { self == .granted }

        public var localizedName: String {
            switch self {
            case .granted: return L10n.t(.permGranted)
            case .denied: return L10n.t(.permDenied)
            case .notDetermined: return L10n.t(.permNotDetermined)
            }
        }
    }

    /// Non-prompting check for the system-audio / screen recording permission.
    public static var screenRecording: Status {
        if CGPreflightScreenCaptureAccess() { return .granted }
        // CGPreflight only tells us "not granted"; macOS does not expose whether
        // the user said "no" or never answered. Treat it as not determined so the
        // UI always offers a way forward.
        return .notDetermined
    }

    /// Asks the system to show the screen-recording prompt and registers the app
    /// in System Settings. Returns the (possibly stale) preflight result.
    @discardableResult
    public static func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public static var microphone: Status {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }

    public static func requestMicrophone() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    public static func openScreenRecordingSettings() {
        openSettingsPane("Privacy_ScreenCapture")
    }

    public static func openMicrophoneSettings() {
        openSettingsPane("Privacy_Microphone")
    }

    private static func openSettingsPane(_ anchor: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") else { return }
        NSWorkspace.shared.open(url)
    }
}
