import AirMovKit
import AppKit
import SwiftUI

/// Renders the main views off-screen to PNG files. Used to check layout and
/// typography without a screen recording permission.
@MainActor
enum SnapshotTool {
    static func run(outputDirectory: URL) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        RenderMode.isSnapshotting = true
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let coordinator = AppCoordinator()

        render("menu-bar", size: CGSize(width: 302, height: 470), directory: outputDirectory) {
            VStack(spacing: 0) {
                MenuBarView()
                    .environmentObject(coordinator)
                    .environmentObject(coordinator.settings)
                    .environmentObject(coordinator.recorder)
                Spacer(minLength: 0)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }

        render("settings", size: CGSize(width: 540, height: 430), directory: outputDirectory) {
            SettingsView()
                .environmentObject(coordinator)
                .environmentObject(coordinator.settings)
        }

        render("control-bar", size: CGSize(width: 220, height: 60), directory: outputDirectory) {
            ZStack {
                Color(red: 0.12, green: 0.14, blue: 0.2)
                ControlBarView()
                    .environmentObject(coordinator)
                    .environmentObject(coordinator.recorder)
            }
        }

        render("countdown", size: CGSize(width: 260, height: 260), directory: outputDirectory) {
            ZStack {
                Color(red: 0.2, green: 0.22, blue: 0.3)
                CountdownView(count: 3)
            }
        }

        let sample = RecordingResult(
            url: URL(fileURLWithPath: "/Users/Shared/Screen Recording 2026-11-23 at 17.02.10.mp4"),
            duration: 94,
            fileSize: 24_800_000,
            pixelWidth: 2560,
            pixelHeight: 1600,
            hasAudio: true
        )
        render("thumbnail", size: CGSize(width: 320, height: 320), directory: outputDirectory) {
            ZStack {
                Color(red: 0.2, green: 0.22, blue: 0.3)
                ThumbnailView(result: sample, thumbnail: nil)
                    .environmentObject(coordinator)
            }
        }

        render("window-picker", size: CGSize(width: 620, height: 470), directory: outputDirectory) {
            WindowPickerView()
                .environmentObject(coordinator)
                .environmentObject(coordinator.settings)
        }
    }

    private static func render<V: View>(
        _ name: String,
        size: CGSize,
        directory: URL,
        @ViewBuilder content: () -> V
    ) {
        let renderer = ImageRenderer(content: content().frame(width: size.width, height: size.height))
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else {
            print("snapshot \(name): failed")
            return
        }
        let url = directory.appendingPathComponent("\(name).png")
        do {
            try png.write(to: url)
            print("snapshot \(name): \(url.path)")
        } catch {
            print("snapshot \(name): \(error.localizedDescription)")
        }
    }
}
