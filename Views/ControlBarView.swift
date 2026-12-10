import AirMovKit
import SwiftUI

struct ControlBarView: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var recorder: Recorder

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                PulsingDot(color: recorder.phase == .paused ? .orange : .red, size: 7)
                Text(TimeFormat.clock(recorder.elapsed))
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            .padding(.leading, 2)

            Rectangle()
                .fill(.white.opacity(0.2))
                .frame(width: 1, height: 14)

            CircleGlyphButton(
                systemName: recorder.phase == .paused ? "play.fill" : "pause.fill",
                tint: .white,
                help: recorder.phase == .paused ? L10n.t(.controlResume) : L10n.t(.controlPause)
            ) {
                app.togglePause()
            }

            CircleGlyphButton(systemName: "stop.fill", tint: .red, help: L10n.t(.controlStop)) {
                app.stopRecording()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.72))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
        .fixedSize()
    }
}

struct CountdownView: View {
    let count: Int

    var body: some View {
        VStack(spacing: 6) {
            Text("\(count)")
                .font(.system(size: 92, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .id(count)
                .transition(.asymmetric(insertion: .scale(scale: 0.7).combined(with: .opacity), removal: .opacity))
            Text(L10n.t(.countdownTitle))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
        }
        .frame(width: 200, height: 200)
        .background(
            Circle()
                .fill(Color.black.opacity(0.55))
                .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 1))
        )
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: count)
    }
}
