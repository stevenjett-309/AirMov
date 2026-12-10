import AirMovKit
import AppKit
import SwiftUI

/// A behind-window material view for popovers and panels.
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blending: NSVisualEffectView.BlendingMode = .behindWindow
    var emphasized: Bool = false

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .active
        view.isEmphasized = emphasized
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
        view.isEmphasized = emphasized
    }
}

struct HairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 1)
    }
}

/// Row with a leading SF Symbol, a title and a trailing control, highlighted on hover.
struct OptionRow<Trailing: View>: View {
    let icon: String
    let title: String
    var iconColor: Color = .secondary
    var action: (() -> Void)?
    @ViewBuilder var trailing: () -> Trailing

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 18)
            Text(title)
                .font(.system(size: 12.5))
                .lineLimit(1)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHovering && action != nil ? Color.primary.opacity(0.07) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering && action != nil
        }
        .onTapGesture {
            action?()
        }
    }
}

struct ActionRow: View {
    let icon: String
    let title: String
    var shortcut: String?
    var iconColor: Color = .secondary
    let action: () -> Void

    var body: some View {
        OptionRow(icon: icon, title: title, iconColor: iconColor, action: action) {
            if let shortcut {
                Text(shortcut)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

/// Set while views are rendered off-screen (animations cannot run there).
enum RenderMode {
    static var isSnapshotting = false
}

/// A tiny pulsing record dot.
struct PulsingDot: View {
    var color: Color = .red
    var size: CGFloat = 8
    @State private var animate = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(
                Circle()
                    .stroke(color.opacity(0.5), lineWidth: 1)
                    .scaleEffect(animate ? 2.4 : 1)
                    .opacity(animate ? 0 : 0.8)
            )
            .onAppear {
                guard !RenderMode.isSnapshotting else { return }
                withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) {
                    animate = true
                }
            }
    }
}

struct CircleGlyphButton: View {
    let systemName: String
    var tint: Color = .primary
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovering ? tint : tint.opacity(0.85))
                .frame(width: 26, height: 26)
                .background(
                    Circle().fill(Color.primary.opacity(hovering ? 0.12 : 0.06))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
    }
}

struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.tertiary)
    }
}

/// Capsule badge used for permission state.
struct StatusBadge: View {
    enum Kind {
        case ok
        case warning
        case neutral
    }

    let text: String
    var kind: Kind = .neutral

    private var color: Color {
        switch kind {
        case .ok: return .green
        case .warning: return .orange
        case .neutral: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text).font(.system(size: 10.5, weight: .medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }
}

/// Simple bordered container used by the settings panes.
struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06))
        )
    }
}
