import AirMovKit
import Foundation

/// Runs the bundled UxPlay AirPlay receiver.
///
/// UxPlay renders the mirrored phone into a normal window ("OpenGL renderer"),
/// which any streaming app can capture by window. The receiver is started as a
/// child process so starting/stopping it never requires a terminal.
@MainActor
final class AirPlayReceiver: ObservableObject {
    enum State: Equatable {
        case notInstalled
        case stopped
        case starting
        case running
        case failed(String)

        var isRunning: Bool {
            switch self {
            case .starting, .running: return true
            default: return false
            }
        }
    }

    struct Installation {
        let binary: URL
        let plugins: URL
    }

    @Published private(set) var state: State = .stopped
    @Published private(set) var serverName: String = "AirMov"

    private var process: Process?
    private var installation: Installation?
    private let logURL: URL = {
        let directory = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/AirMov", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("receiver.log")
    }()

    init() {
        installation = Self.locate()
        state = installation == nil ? .notInstalled : .stopped
    }

    var isInstalled: Bool { installation != nil }

    static func locate() -> Installation? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        let base = resources.appendingPathComponent("Receiver", isDirectory: true)
        let binary = base.appendingPathComponent("uxplay")
        let plugins = base.appendingPathComponent("gst-plugins", isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.isExecutableFile(atPath: binary.path),
              FileManager.default.fileExists(atPath: plugins.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else { return nil }
        return Installation(binary: binary, plugins: plugins)
    }

    func start(name: String = "AirMov") {
        guard let installation else {
            state = .notInstalled
            return
        }
        guard process == nil else { return }
        serverName = name
        state = .starting

        let registry = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AirMov", isDirectory: true)
        try? FileManager.default.createDirectory(at: registry, withIntermediateDirectories: true)

        let task = Process()
        task.executableURL = installation.binary
        // Quality/latency tuning:
        //  -vd vtdec        hardware H.264 decoding through VideoToolbox
        //  -s 2560x1440@60  ask the phone for more than 1080p
        //  -al 0.1          tell the client it may buffer only 100 ms of audio
        //  -nc              keep the window open if the phone stops mirroring
        task.arguments = [
            "-n", name,
            "-vd", "vtdec",
            "-s", "2560x1440@60",
            "-al", "0.1",
            "-nc",
        ]
        var environment = ProcessInfo.processInfo.environment
        environment["GST_PLUGIN_SYSTEM_PATH_1_0"] = installation.plugins.path
        environment["GST_PLUGIN_PATH"] = ""
        environment["GST_REGISTRY"] = registry.appendingPathComponent("gst-registry.bin").path
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["DYLD_FALLBACK_LIBRARY_PATH"] = "/opt/homebrew/lib"
        environment["GST_PLUGIN_FEATURE_RANK"] = "vtdec:MAX"
        task.environment = environment

        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        if let handle = try? FileHandle(forWritingTo: logURL) {
            task.standardOutput = handle
            task.standardError = handle
        }

        task.terminationHandler = { [weak self] finished in
            DispatchQueue.main.async {
                guard let self else { return }
                self.process = nil
                if finished.terminationStatus == 0 || finished.terminationReason == .uncaughtSignal {
                    self.state = .stopped
                } else {
                    self.state = .failed("接收器退出（\(finished.terminationStatus)）")
                }
            }
        }

        do {
            try task.run()
            process = task
            // UxPlay needs a few seconds to scan GStreamer plugins and start
            // advertising itself over Bonjour.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard let self, self.process != nil else { return }
                self.state = .running
            }
        } catch {
            Log.error("Unable to start the AirPlay receiver: \(error.localizedDescription)")
            state = .failed(error.localizedDescription)
        }
    }

    func stop() {
        guard let process else {
            state = installation == nil ? .notInstalled : .stopped
            return
        }
        process.terminate()
        self.process = nil
        state = .stopped
    }

    func toggle() {
        if state.isRunning {
            stop()
        } else {
            start()
        }
    }

    var logPath: String { logURL.path }
}
