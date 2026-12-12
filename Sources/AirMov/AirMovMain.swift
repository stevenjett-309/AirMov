import AirMovKit
import AppKit
import AVFoundation

@main
struct AirMovMain {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--diagnose") {
            Diagnostics.run()
            exit(0)
        }

        if CommandLine.arguments.contains("--ios-probe") {
            exit(IOSProbe.run())
        }

        if let index = CommandLine.arguments.firstIndex(of: "--diagnose-out"),
           index + 1 < CommandLine.arguments.count {
            let path = CommandLine.arguments[index + 1]
            try? Diagnostics.text().write(toFile: path, atomically: true, encoding: .utf8)
            exit(0)
        }

        if let index = CommandLine.arguments.firstIndex(of: "--snapshot") {
            let path = index + 1 < CommandLine.arguments.count ? CommandLine.arguments[index + 1] : "build/snapshots"
            SnapshotTool.run(outputDirectory: URL(fileURLWithPath: path, isDirectory: true))
            exit(0)
        }

        if let index = CommandLine.arguments.firstIndex(of: "--audio-test") {
            var seconds = 2.0
            if index + 1 < CommandLine.arguments.count, let parsed = Double(CommandLine.arguments[index + 1]) {
                seconds = min(max(parsed, 1), 10)
            }
            exit(AudioPathTest.run(seconds: seconds))
        }

        if let index = CommandLine.arguments.firstIndex(of: "--capture-test") {
            var seconds = 3.0
            if index + 1 < CommandLine.arguments.count, let parsed = Double(CommandLine.arguments[index + 1]) {
                seconds = min(max(parsed, 1), 15)
            }
            let audio = !CommandLine.arguments.contains("--no-audio")
            let codec: AVVideoCodecType = CommandLine.arguments.contains("--hevc") ? .hevc : .h264
            let keep = CommandLine.arguments.contains("--keep")
            let stress = CommandLine.arguments.contains("--stress")
            let microphone = CommandLine.arguments.contains("--mic")
            exit(CaptureSelfTest.run(seconds: seconds, keepFile: keep, audio: audio, codec: codec, stress: stress, microphone: microphone))
        }

        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
