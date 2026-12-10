import AirMovKit
import AVFoundation
import Combine
import Foundation

/// Keeps the list of USB-connected iPhones/iPads that can be mirrored.
@MainActor
final class IOSDeviceMonitor: ObservableObject {
    @Published private(set) var devices: [IOSScreenDevice] = []
    @Published private(set) var isScanning = false
    @Published private(set) var permissionDenied = false

    private var observers: [NSObjectProtocol] = []
    private var scanTask: Task<Void, Never>?
    private var timers: [Timer] = []

    func start() {
        IOSScreenCapture.enable()

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .AVCaptureDeviceWasConnected,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRescan(after: 0.6) }
        })
        observers.append(center.addObserver(
            forName: .AVCaptureDeviceWasDisconnected,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRescan(after: 0.2) }
        })

        // The CoreMediaIO flag takes a moment to take effect, so scan a few
        // times after launch as well.
        for delay in [0.4, 1.2, 2.5, 4.5] {
            let timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
            timers.append(timer)
        }
        refresh()
    }

    func refresh() {
        guard !isScanning else { return }
        isScanning = true
        scanTask = Task { [weak self] in
            let devices = await Task.detached(priority: .userInitiated) {
                IOSScreenCapture.availableDevices()
            }.value
            guard let self else { return }
            self.devices = devices
            self.isScanning = false
            if !devices.isEmpty {
                Log.info("iOS mirror devices: \(devices.map { "\($0.name) \($0.resolutionDescription)" }.joined(separator: ", "))")
            }
        }
    }

    private func scheduleRescan(after delay: TimeInterval) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            self?.refresh()
        }
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
