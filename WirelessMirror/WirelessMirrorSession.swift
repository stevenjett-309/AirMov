import AirMovKit
import AVFoundation
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Captures the display that hosts the wireless mirror and hands frames to the
/// mirror window. In AirPlay mode the phone rectangle is discovered from the
/// pixels (the phone is letterboxed on top of a black display).
final class WirelessMirrorSession: NSObject {
    enum State {
        case connecting
        case streaming
        case failed(String)
    }

    let source: MirrorSource
    var onSampleBuffer: ((CMSampleBuffer) -> Void)?
    var onStateChange: ((State) -> Void)?
    /// Crop rectangle in display points, top-left origin.
    var onAutoCrop: ((CGRect) -> Void)?
    private(set) var stateSnapshot: State = .connecting

    private var stream: SCStream?
    private let queue = DispatchQueue(label: "com.airmov.wirelessmirror", qos: .userInitiated)
    private let ownBundleID = Bundle.main.bundleIdentifier
    private var isStopping = false
    private var lastDetection = Date.distantPast
    private var deliveredCrop: CGRect?

    init(source: MirrorSource) {
        self.source = source
        super.init()
    }

    func start() {
        guard let ownBundleID else {
            fail(L10n.t(.errorNoContent))
            return
        }
        Task { [weak self] in
            let content = try? await SCShareableContent.current
            let applications = content?.applications.filter { $0.bundleIdentifier == ownBundleID } ?? []
            self?.queue.async {
                self?.startWith(applications: applications)
            }
        }
    }

    private func startWith(applications: [SCRunningApplication]) {
        queue.async { [self] in
            let filter = SCContentFilter(
                display: source.display,
                excludingApplications: applications,
                exceptingWindows: []
            )
            let config = SCStreamConfiguration()
            config.sourceRect = CGRect(origin: .zero, size: source.displaySize)
            config.width = max(2, Int(source.displaySize.width * source.backingScale))
            config.height = max(2, Int(source.displaySize.height * source.backingScale))
            config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.queueDepth = 4
            config.showsCursor = false
            config.scalesToFit = false

            do {
                let stream = SCStream(filter: filter, configuration: config, delegate: self)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                self.stream = stream
                stream.startCapture { [weak self] error in
                    guard let self else { return }
                    self.queue.async {
                        if let error {
                            self.fail(error.localizedDescription)
                        } else {
                            self.post(.streaming)
                        }
                    }
                }
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    func stop() {
        queue.async { [self] in
            guard !isStopping else { return }
            isStopping = true
            stream?.stopCapture { _ in }
            stream = nil
        }
    }

    private func fail(_ message: String) {
        post(.failed(message))
    }

    private func post(_ state: State) {
        DispatchQueue.main.async { [weak self] in
            self?.stateSnapshot = state
            self?.onStateChange?(state)
        }
    }

    // MARK: - Pixel based detection (AirPlay mode)

    private func detectContent(in pixelBuffer: CVPixelBuffer) -> CGRect? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer), width > 16, height > 16 else { return nil }

        let step = 6
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in stride(from: 0, to: height, by: step) {
            let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: UInt8.self)
            for x in stride(from: 0, to: width, by: step) {
                let pixel = row + x * 4
                let value = max(Int(pixel[0]), max(Int(pixel[1]), Int(pixel[2]))) // BGRA
                if value > 14 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX > minX, maxY > minY else { return nil }
        let pixelWidth = CGFloat(maxX - minX)
        let pixelHeight = CGFloat(maxY - minY)
        let aspect = pixelWidth / pixelHeight
        guard aspect > 0.3, aspect < 0.8, pixelWidth > 120, pixelHeight > 200 else { return nil }
        let scale = source.backingScale
        return CGRect(
            x: CGFloat(minX) / scale,
            y: CGFloat(minY) / scale,
            width: pixelWidth / scale,
            height: pixelHeight / scale
        )
    }
}

extension WirelessMirrorSession: SCStreamOutput, SCStreamDelegate {
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !isStopping else { return }
        if let statusNumber = CMGetAttachment(
            sampleBuffer,
            key: SCStreamFrameInfo.status.rawValue as CFString,
            attachmentModeOut: nil
        ) as? NSNumber,
           let status = SCFrameStatus(rawValue: statusNumber.intValue),
           status != .complete, status != .started {
            return
        }
        if source.isAuto, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) {
            let now = Date()
            if now.timeIntervalSince(lastDetection) > 1.5 {
                lastDetection = now
                if let crop = detectContent(in: pixels) {
                    if deliveredCrop == nil || deliveredCrop!.width < crop.width - 2 {
                        deliveredCrop = crop
                        DispatchQueue.main.async { [weak self] in
                            self?.onAutoCrop?(crop)
                        }
                    }
                }
            }
        }
        guard let copy = Self.retimed(sampleBuffer) else { return }
        onSampleBuffer?(copy)
    }

    private static func retimed(_ sampleBuffer: CMSampleBuffer) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: .zero,
            decodeTimeStamp: .invalid
        )
        var output: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleBufferOut: &output
        )
        return status == noErr ? output : nil
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { [self] in
            guard !isStopping else { return }
            fail(error.localizedDescription)
        }
    }
}
