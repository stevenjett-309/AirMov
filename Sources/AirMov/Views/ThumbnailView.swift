import AirMovKit
import AppKit
import SwiftUI

struct ThumbnailView: View {
    let result: RecordingResult
    let thumbnail: NSImage?

    @EnvironmentObject private var app: AppCoordinator
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.85))
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Image(systemName: "video")
                        .font(.system(size: 26))
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
            .frame(height: 152)
            .overlay(alignment: .bottomTrailing) {
                Text(result.formattedDuration)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.6), in: Capsule())
                    .padding(6)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                app.openRecording(result)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t(.resultSaved))
                    .font(.system(size: 11.5, weight: .semibold))
                Text(result.url.lastPathComponent)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text([result.resolutionDescription, result.formattedFileSize]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            .padding(.top, 8)
            .padding(.horizontal, 2)

            HStack(spacing: 8) {
                Button {
                    app.openRecording(result)
                } label: {
                    Label(L10n.t(.resultOpenInPlayer), systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)

                Button {
                    app.revealRecording(result)
                } label: {
                    Image(systemName: "folder")
                        .frame(width: 16)
                }
                .controlSize(.small)
                .help(L10n.t(.revealInFinder))

                Button {
                    app.dismissThumbnail()
                } label: {
                    Image(systemName: "xmark")
                        .frame(width: 16)
                }
                .controlSize(.small)
                .help(L10n.t(.close))
            }
            .padding(.top, 9)
        }
        .padding(12)
        .frame(width: 320)
        .background(VisualEffectView(material: .hudWindow))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.1))
        )
        .onHover { hovering = $0 }
    }
}
