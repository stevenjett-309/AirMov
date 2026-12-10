import AirMovKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Where the wireless mirror lives.
///
/// * iPhone Mirroring exposes a window (com.apple.ScreenContinuity) that can be
///   located exactly.
/// * AirPlay mirroring does not expose any captureable window at all: macOS
///   letterboxes the phone screen on top of the display. In that case the phone
///   rectangle is discovered from the pixels themselves.
struct MirrorSource {
    let display: SCDisplay
    let displaySize: CGSize
    let backingScale: CGFloat
    /// nil when the rectangle has to be discovered from the pixels.
    let windowID: CGWindowID?
    /// Crop rectangle in display points, top-left origin.
    var crop: CGRect
    /// Where to place the AirMov window (AppKit coordinates).
    var globalFrame: CGRect
    let title: String

    var isAuto: Bool { windowID == nil }

    static func findWindow() async -> MirrorSource? {
        do {
            let content = try await SCShareableContent.current
            let candidates = content.windows.filter { window in
                guard window.isOnScreen, window.frame.width >= 120, window.frame.height >= 120 else { return false }
                let bundle = window.owningApplication?.bundleIdentifier
                if bundle == "com.apple.ScreenContinuity" { return true }
                let owner = window.owningApplication?.applicationName ?? ""
                let title = window.title ?? ""
                return owner.contains("AirPlay") || title.contains("AirPlay") || title.contains("隔空播放")
            }
            guard let window = candidates.max(by: {
                $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height
            }) else { return nil }

            let screen = NSScreen.screens.first { $0.frame.intersects(window.frame) } ?? NSScreen.main
            guard let screen, let displayID = screen.displayID,
                  let display = content.displays.first(where: { $0.displayID == displayID })
            else { return nil }

            let scale = screen.backingScaleFactor
            // SCWindow frames include the drop shadow.
            let shadowInset: CGFloat = 24
            let contentFrame = window.frame.insetBy(dx: shadowInset, dy: shadowInset)
            let crop = CGRect(
                x: contentFrame.minX - screen.frame.minX,
                y: screen.frame.maxY - contentFrame.maxY,
                width: contentFrame.width,
                height: contentFrame.height
            )
            return MirrorSource(
                display: display,
                displaySize: screen.frame.size,
                backingScale: scale,
                windowID: window.windowID,
                crop: crop,
                globalFrame: contentFrame,
                title: window.title ?? ""
            )
        } catch {
            Log.error("Unable to find a mirror window: \(error.localizedDescription)")
            return nil
        }
    }

    /// AirPlay mode: capture the display and discover the letterboxed phone
    /// rectangle from the pixels.
    static func displayOnly() async -> MirrorSource? {
        do {
            let content = try await SCShareableContent.current
            guard let display = content.displays.first else { return nil }
            let screen = NSScreen.screens.first { $0.displayID == display.displayID } ?? NSScreen.main
            guard let screen else { return nil }
            let size = screen.frame.size
            return MirrorSource(
                display: display,
                displaySize: size,
                backingScale: screen.backingScaleFactor,
                windowID: nil,
                crop: CGRect(origin: .zero, size: size),
                globalFrame: CGRect(origin: .zero, size: size),
                title: L10n.t(.iosWireless)
            )
        } catch {
            Log.error("Unable to set up display mirroring: \(error.localizedDescription)")
            return nil
        }
    }
}
