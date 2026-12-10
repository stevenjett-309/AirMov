import AVFoundation
import AppKit
import Foundation

/// A finished recording on disk.
public struct RecordingResult: Identifiable, Sendable {
    public let id = UUID()
    public let url: URL
    public let duration: TimeInterval
    public let fileSize: Int64
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let hasAudio: Bool
    public let createdAt: Date

    public init(
        url: URL,
        duration: TimeInterval,
        fileSize: Int64,
        pixelWidth: Int,
        pixelHeight: Int,
        hasAudio: Bool,
        createdAt: Date = Date()
    ) {
        self.url = url
        self.duration = duration
        self.fileSize = fileSize
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.hasAudio = hasAudio
        self.createdAt = createdAt
    }

    public var formattedDuration: String {
        let total = max(0, Int(duration.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public var formattedFileSize: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: fileSize)
    }

    public var resolutionDescription: String {
        guard pixelWidth > 0, pixelHeight > 0 else { return "" }
        return "\(pixelWidth) × \(pixelHeight)"
    }

    public static func load(url: URL, fallbackDuration: TimeInterval) async -> RecordingResult {
        let asset = AVURLAsset(url: url)
        var duration = fallbackDuration
        if let loaded = try? await asset.load(.duration), loaded.seconds.isFinite, loaded.seconds > 0 {
            duration = loaded.seconds
        }
        var width = 0
        var height = 0
        var hasAudio = false
        if let tracks = try? await asset.load(.tracks) {
            hasAudio = tracks.contains { $0.mediaType == .audio }
            if let videoTrack = tracks.first(where: { $0.mediaType == .video }),
               let naturalSize = try? await videoTrack.load(.naturalSize) {
                width = Int(naturalSize.width.rounded())
                height = Int(naturalSize.height.rounded())
            }
        }
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)??.int64Value ?? 0
        return RecordingResult(
            url: url,
            duration: duration,
            fileSize: fileSize,
            pixelWidth: width,
            pixelHeight: height,
            hasAudio: hasAudio,
            createdAt: Date()
        )
    }
}

public enum VideoThumbnail {
    public static func make(for url: URL, at seconds: Double = 0.4, maxSize: CGSize = CGSize(width: 640, height: 360)) async -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = maxSize
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        do {
            let (cgImage, _) = try await generator.image(at: time)
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        } catch {
            Log.debug("Thumbnail generation failed: \(error.localizedDescription)")
            return nil
        }
    }
}

public enum RecordingOutput {
    public static func makeURL(in directory: URL, date: Date = Date()) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = L10n.current == .chinese ? "yyyy-MM-dd HH.mm.ss" : "yyyy-MM-dd 'at' HH.mm.ss"
        let prefix = L10n.current == .chinese ? "屏幕录制" : "Screen Recording"
        let stem = "\(prefix) \(formatter.string(from: date))"
        let manager = FileManager.default

        var candidate = directory.appendingPathComponent(stem).appendingPathExtension("mp4")
        var suffix = 2
        while manager.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(stem)-\(suffix)").appendingPathExtension("mp4")
            suffix += 1
        }
        return candidate
    }

    public static func availableCapacity(at directory: URL) -> Int64? {
        guard let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]) else {
            return nil
        }
        return values.volumeAvailableCapacityForImportantUsage
    }

    public static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}
